(function () {
  var w = typeof window !== 'undefined' ? window : this;
  if (!w || w.__mbCompat) { return; }
  w.__mbCompat = 1;

  // --- RegExp lookbehind (Safari/iOS WebKit before 16.4 throws SyntaxError) ---
  var NativeRegExp = w.RegExp;
  var hasLookbehind = true;
  try { new NativeRegExp('(?<!a)b'); } catch (e) { hasLookbehind = false; }

  if (!hasLookbehind) {
    try {
      var LB_LEAD = /^\(\?<([=!])/;
      var LB_ANY = /\(\?<[=!]/;

      // Reads one leading lookbehind group "(?<=...)" or "(?<!...)" and returns
      // its body plus the remaining pattern, or null when the group is not a
      // well-formed leading lookbehind.
      var readLookbehind = function (pattern) {
        var m = LB_LEAD.exec(pattern);
        if (!m) { return null; }
        var negated = m[1] === '!';
        var depth = 1;
        var i = 4;
        var inClass = false;
        while (i < pattern.length) {
          var c = pattern.charAt(i);
          if (c === '\\') { i += 2; continue; }
          if (inClass) {
            if (c === ']') { inClass = false; }
            i++;
            continue;
          }
          if (c === '[') { inClass = true; i++; continue; }
          if (c === '(') { depth++; i++; continue; }
          if (c === ')') {
            depth--;
            if (depth === 0) {
              return { negated: negated, body: pattern.slice(4, i), rest: pattern.slice(i + 1) };
            }
            i++;
            continue;
          }
          i++;
        }
        return null;
      };

      var parseLeading = function (pattern) {
        var checks = [];
        var rest = pattern;
        for (;;) {
          var lb = readLookbehind(rest);
          if (!lb) { break; }
          checks.push(lb);
          rest = lb.rest;
          if (checks.length > 4) { return null; }
        }
        if (checks.length === 0) { return null; }
        return { checks: checks, rest: rest };
      };

      var defProp = function (obj, key, value) {
        Object.defineProperty(obj, key, { value: value, writable: true, enumerable: false, configurable: true });
      };

      var LBRegExp = function (source, flags, checks, rest) {
        defProp(this, '__mbLB', true);
        // Native RegExp accessors (source, flags, global, ...) are getters
        // without setters, so the values must be own data properties.
        defProp(this, 'source', source);
        defProp(this, 'flags', flags);
        defProp(this, 'global', flags.indexOf('g') !== -1);
        defProp(this, 'ignoreCase', flags.indexOf('i') !== -1);
        defProp(this, 'multiline', flags.indexOf('m') !== -1);
        defProp(this, 'dotAll', flags.indexOf('s') !== -1);
        defProp(this, 'unicode', flags.indexOf('u') !== -1);
        defProp(this, 'sticky', flags.indexOf('y') !== -1);
        defProp(this, 'hasIndices', flags.indexOf('d') !== -1);
        var tailFlags = flags.replace(/[gyd]/g, '');
        var compiled = [];
        for (var k = 0; k < checks.length; k++) {
          var body = checks[k].body;
          if (body === '') {
            compiled.push({ negated: checks[k].negated, re: null });
          } else {
            compiled.push({
              negated: checks[k].negated,
              re: new NativeRegExp('(?:' + body + ')(?![\\s\\S])', tailFlags.replace(/[^imsu]/g, ''))
            });
          }
        }
        this._checks = compiled;
        this._lastIndex = 0;
        this._plain = new NativeRegExp(rest === '' ? '(?:)' : rest, tailFlags + 'y');
      };
      LBRegExp.prototype = Object.create(NativeRegExp.prototype);
      LBRegExp.prototype.constructor = LBRegExp;
      try {
        Object.defineProperty(LBRegExp.prototype, Symbol.toStringTag, { value: 'RegExp', configurable: true });
      } catch (e) {}
      Object.defineProperty(LBRegExp.prototype, 'lastIndex', {
        get: function () { return this._lastIndex; },
        set: function (v) { this._lastIndex = Number(v) || 0; },
        configurable: true
      });

      LBRegExp.prototype._allowed = function (str, i) {
        for (var k = 0; k < this._checks.length; k++) {
          var c = this._checks[k];
          var matched = false;
          if (c.re === null) {
            matched = true;
          } else if (i > 0) {
            matched = c.re.test(str.slice(0, i));
          }
          if (c.negated === matched) { return false; }
        }
        return true;
      };

      LBRegExp.prototype.exec = function (str) {
        str = String(str);
        var len = str.length;
        var g = this.global;
        var y = this.sticky;
        var start = (g || y) ? this._lastIndex : 0;
        if (start < 0 || start > len) {
          if (g || y) { this._lastIndex = 0; }
          return null;
        }
        for (var i = start; i <= len; i++) {
          if (y && i !== start) { break; }
          if (!this._allowed(str, i)) { continue; }
          this._plain.lastIndex = i;
          var m = this._plain.exec(str);
          if (m) {
            if (g || y) { this._lastIndex = i + m[0].length; }
            return m;
          }
        }
        if (g || y) { this._lastIndex = 0; }
        return null;
      };

      LBRegExp.prototype.test = function (str) {
        return this.exec(str) !== null;
      };

      LBRegExp.prototype.toString = function () {
        return '/' + String(this.source).replace(/\//g, '\\/') + '/' + this.flags;
      };

      var substitute = function (m, str, replacement) {
        if (typeof replacement === 'function') {
          var args = [];
          for (var i = 0; i < m.length; i++) { args.push(m[i]); }
          args.push(m.index, str);
          if (m.groups) { args.push(m.groups); }
          return String(replacement.apply(undefined, args));
        }
        replacement = String(replacement);
        var out = '';
        for (var j = 0; j < replacement.length; j++) {
          var c = replacement.charAt(j);
          if (c !== '$' || j + 1 >= replacement.length) { out += c; continue; }
          var d = replacement.charAt(j + 1);
          if (d === '$') { out += '$'; j++; }
          else if (d === '&') { out += m[0]; j++; }
          else if (d === '`') { out += str.slice(0, m.index); j++; }
          else if (d === "'") { out += str.slice(m.index + m[0].length); j++; }
          else if (d >= '1' && d <= '9') {
            var num = d;
            if (j + 2 < replacement.length) {
              var d2 = replacement.charAt(j + 2);
              if (d2 >= '0' && d2 <= '9') { num += d2; }
            }
            var idx = Number(num);
            if (num.length === 2 && idx < m.length) { out += m[idx] === undefined ? '' : m[idx]; j += 2; }
            else if (Number(d) < m.length) { out += m[Number(d)] === undefined ? '' : m[Number(d)]; j += 1; }
            else { out += '$'; }
          } else { out += '$'; }
        }
        return out;
      };

      LBRegExp.prototype[Symbol.replace] = function (str, replacement) {
        str = String(str);
        if (!this.global) {
          var m0 = this.exec(str);
          if (!m0) { return str; }
          return str.slice(0, m0.index) + substitute(m0, str, replacement) + str.slice(m0.index + m0[0].length);
        }
        var out = '';
        var last = 0;
        this._lastIndex = 0;
        for (;;) {
          var m = this.exec(str);
          if (!m) { break; }
          out += str.slice(last, m.index);
          out += substitute(m, str, replacement);
          last = m.index + m[0].length;
          if (m[0].length === 0) {
            this._lastIndex = m.index + 1;
            if (this._lastIndex > str.length) { break; }
          }
        }
        out += str.slice(last);
        return out;
      };

      LBRegExp.prototype[Symbol.match] = function (str) {
        str = String(str);
        if (!this.global) { return this.exec(str); }
        var out = [];
        this._lastIndex = 0;
        for (;;) {
          var m = this.exec(str);
          if (!m) { break; }
          out.push(m[0]);
          if (m[0].length === 0) {
            this._lastIndex = m.index + 1;
            if (this._lastIndex > str.length) { break; }
          }
        }
        return out.length ? out : null;
      };

      LBRegExp.prototype[Symbol.search] = function (str) {
        str = String(str);
        var prev = this._lastIndex;
        this._lastIndex = 0;
        var m = this.exec(str);
        this._lastIndex = prev;
        return m ? m.index : -1;
      };

      LBRegExp.prototype[Symbol.split] = function (str, limit) {
        str = String(str);
        var lim = limit === undefined ? 4294967295 : (Number(limit) >>> 0);
        if (lim === 0) { return []; }
        var out = [];
        var p = 0;
        var prevLast = this._lastIndex;
        if (!this.global) { this._lastIndex = 0; }
        for (;;) {
          if (p >= str.length) { break; }
          var m = this.exec(str);
          if (!m) { break; }
          if (m.index >= str.length) { break; }
          var e = m.index + m[0].length;
          if (e === p && m[0].length === 0) {
            this._lastIndex = this._lastIndex + 1;
            if (this._lastIndex > str.length) { break; }
            continue;
          }
          out.push(str.slice(p, m.index));
          if (out.length === lim) { this._lastIndex = prevLast; return out; }
          for (var k = 1; k < m.length; k++) {
            out.push(m[k]);
            if (out.length === lim) { this._lastIndex = prevLast; return out; }
          }
          p = e;
          if (!this.global) { this._lastIndex = 0; }
        }
        out.push(str.slice(p));
        this._lastIndex = prevLast;
        return out.slice(0, lim);
      };

      var CompatRegExp = function RegExp(pattern, flags) {
        var source;
        var fl = flags;
        if (pattern instanceof LBRegExp) {
          source = pattern.source;
          if (fl === undefined) { fl = pattern.flags; }
        } else if (pattern instanceof NativeRegExp) {
          source = pattern.source;
          if (fl === undefined) { fl = pattern.flags; }
        } else if (pattern === undefined) {
          source = '(?:)';
        } else {
          source = String(pattern);
        }
        if (fl !== undefined && fl !== null) { fl = String(fl); }
        var parsed = parseLeading(source);
        if (parsed && !LB_ANY.test(parsed.rest)) {
          var tailFlags = (fl || '').replace(/[gyd]/g, '');
          var ok = true;
          for (var k = 0; k < parsed.checks.length; k++) {
            try {
              new NativeRegExp('(?:' + parsed.checks[k].body + ')(?![\\s\\S])', tailFlags.replace(/[^imsu]/g, ''));
            } catch (e) { ok = false; break; }
          }
          if (ok) {
            return new LBRegExp(source, fl || '', parsed.checks, parsed.rest);
          }
        }
        if (fl === undefined) { return new NativeRegExp(source); }
        return new NativeRegExp(source, fl);
      };
      CompatRegExp.prototype = NativeRegExp.prototype;
      try {
        Object.defineProperty(CompatRegExp, Symbol.hasInstance, {
          value: function (v) { return v instanceof NativeRegExp; },
          configurable: true
        });
      } catch (e) {}
      w.RegExp = CompatRegExp;
    } catch (e) {}
  }

  // --- structuredClone (Safari 15.4+) ---
  if (typeof w.structuredClone !== 'function') {
    try {
      var cloneValue = function (value) {
        if (value === null || typeof value !== 'object') { return value; }
        if (value instanceof Date) { return new Date(value.getTime()); }
        if (value instanceof NativeRegExp) { return new NativeRegExp(value.source, value.flags); }
        if (typeof Map !== 'undefined' && value instanceof Map) {
          var map = new Map();
          value.forEach(function (v, k) { map.set(k, cloneValue(v)); });
          return map;
        }
        if (typeof Set !== 'undefined' && value instanceof Set) {
          var set = new Set();
          value.forEach(function (v) { set.add(cloneValue(v)); });
          return set;
        }
        if (Object.prototype.toString.call(value) === '[object ArrayBuffer]') { return value.slice(0); }
        if (typeof ArrayBuffer !== 'undefined' && ArrayBuffer.isView(value)) {
          return typeof value.slice === 'function' ? value.slice(0) : new value.constructor(value);
        }
        if (Array.isArray(value)) {
          var arr = [];
          for (var i = 0; i < value.length; i++) { arr.push(cloneValue(value[i])); }
          return arr;
        }
        if (value instanceof Error) {
          var err = new Error(value.message);
          err.name = value.name;
          err.stack = value.stack;
          return err;
        }
        var out = {};
        for (var k in value) {
          if (Object.prototype.hasOwnProperty.call(value, k)) { out[k] = cloneValue(value[k]); }
        }
        return out;
      };
      Object.defineProperty(w, 'structuredClone', {
        value: function (v) { return cloneValue(v); },
        writable: true,
        configurable: true
      });
    } catch (e) {}
  }

  // --- Array.prototype.at / String.prototype.at / TypedArray .at (Safari 15.4+) ---
  if (typeof Array.prototype.at !== 'function') {
    try {
      Object.defineProperty(Array.prototype, 'at', {
        value: function (index) {
          var n = Math.trunc(Number(index)) || 0;
          if (n < 0) { n += this.length; }
          if (n < 0 || n >= this.length) { return undefined; }
          return this[n];
        },
        writable: true,
        configurable: true
      });
    } catch (e) {}
  }
  if (typeof String.prototype.at !== 'function') {
    try {
      Object.defineProperty(String.prototype, 'at', {
        value: function (index) {
          var s = String(this);
          var n = Math.trunc(Number(index)) || 0;
          if (n < 0) { n += s.length; }
          if (n < 0 || n >= s.length) { return undefined; }
          return s.charAt(n);
        },
        writable: true,
        configurable: true
      });
    } catch (e) {}
  }
  try {
    if (typeof Int8Array !== 'undefined' && typeof Int8Array.prototype.at !== 'function') {
      var taProto = Object.getPrototypeOf(Int8Array.prototype);
      Object.defineProperty(taProto, 'at', {
        value: Array.prototype.at,
        writable: true,
        configurable: true
      });
    }
  } catch (e) {}

  // --- crypto.randomUUID (Safari 15.4+) ---
  try {
    if (w.crypto && typeof w.crypto.randomUUID !== 'function' && typeof w.crypto.getRandomValues === 'function') {
      var hex = [];
      for (var h = 0; h < 256; h++) { hex.push((h + 0x100).toString(16).slice(1)); }
      Object.defineProperty(w.crypto, 'randomUUID', {
        value: function () {
          var b = new Uint8Array(16);
          w.crypto.getRandomValues(b);
          b[6] = (b[6] & 0x0f) | 0x40;
          b[8] = (b[8] & 0x3f) | 0x80;
          return hex[b[0]] + hex[b[1]] + hex[b[2]] + hex[b[3]] + '-' +
            hex[b[4]] + hex[b[5]] + '-' + hex[b[6]] + hex[b[7]] + '-' +
            hex[b[8]] + hex[b[9]] + '-' +
            hex[b[10]] + hex[b[11]] + hex[b[12]] + hex[b[13]] + hex[b[14]] + hex[b[15]];
        },
        configurable: true
      });
    }
  } catch (e) {}
})();
