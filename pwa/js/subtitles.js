// Subtitle decoding and parsing. The decode order is fixed by the architecture contract.

const WINDOWS_1252_HIGH = [
  0x20ac, 0xfffd, 0x201a, 0x0192, 0x201e, 0x2026, 0x2020, 0x2021,
  0x02c6, 0x2030, 0x0160, 0x2039, 0x0152, 0xfffd, 0x017d, 0xfffd,
  0xfffd, 0x2018, 0x2019, 0x201c, 0x201d, 0x2022, 0x2013, 0x2014,
  0x02dc, 0x2122, 0x0161, 0x203a, 0x0153, 0xfffd, 0x017e, 0x0178,
];

function decodeWindows1252(bytes) {
  let out = '';
  const chunk = 8192;
  for (let offset = 0; offset < bytes.length; offset += chunk) {
    const end = Math.min(offset + chunk, bytes.length);
    let part = '';
    for (let i = offset; i < end; i += 1) {
      const b = bytes[i];
      if (b < 0x80 || b > 0x9f) {
        part += String.fromCharCode(b);
      } else {
        part += String.fromCharCode(WINDOWS_1252_HIGH[b - 0x80]);
      }
    }
    out += part;
  }
  return out;
}

function decoderFor(encoding) {
  const decoder = new TextDecoder(encoding);
  // Safari and WebKit expose windows-1252; fall back to the table if a build does not.
  if (decoder.encoding !== encoding.toLowerCase().replace('cp1252', 'windows-1252')) {
    return null;
  }
  return decoder;
}

function decodeWindows1252Safe(bytes) {
  const decoder = decoderFor('windows-1252');
  return decoder ? decoder.decode(bytes) : decodeWindows1252(bytes);
}

function decodeUtf8Strict(bytes) {
  return new TextDecoder('utf-8', { fatal: true }).decode(bytes);
}

function detectUtf16ByNuls(bytes) {
  let even = 0;
  let odd = 0;
  const limit = Math.min(256, bytes.length);
  for (let i = 0; i < limit; i += 1) {
    if (bytes[i] === 0) {
      if ((i & 1) === 0) even += 1;
      else odd += 1;
    }
  }
  if (odd >= 10 && odd >= even * 4) return 'utf-16le';
  if (even >= 10 && even >= odd * 4) return 'utf-16be';
  return null;
}

function normalizeCharset(value) {
  if (!value) return null;
  const name = String(value).trim().toLowerCase().replace(/^["']|["']$/g, '');
  if (name === 'utf8' || name === 'utf-8') return 'utf-8';
  if (name === 'utf16' || name === 'utf-16') return 'utf-16';
  if (name === 'utf16le' || name === 'utf-16le' || name === 'unicode') return 'utf-16le';
  if (name === 'utf16be' || name === 'utf-16be') return 'utf-16be';
  if (name === 'cp1252' || name === 'windows-1252') return 'windows-1252';
  if (name === 'iso-8859-1' || name === 'latin1') return 'windows-1252';
  return null;
}

/**
 * Decode raw bytes. Order: BOM, declared charset, nul heuristic, strict UTF-8, Windows-1252.
 */
export function decode(buffer, declaredCharset = null) {
  const bytes = buffer instanceof Uint8Array ? buffer : new Uint8Array(buffer);
  if (bytes.length === 0) return '';

  if (bytes[0] === 0xef && bytes[1] === 0xbb && bytes[2] === 0xbf) {
    return decodeUtf8Strict(bytes.subarray(3));
  }
  if (bytes[0] === 0xff && bytes[1] === 0xfe) {
    const decoder = decoderFor('utf-16le');
    return decoder ? decoder.decode(bytes.subarray(2)) : decodeUtf16Fallback(bytes.subarray(2), true);
  }
  if (bytes[0] === 0xfe && bytes[1] === 0xff) {
    const decoder = decoderFor('utf-16be');
    return decoder ? decoder.decode(bytes.subarray(2)) : decodeUtf16Fallback(bytes.subarray(2), false);
  }

  const declared = normalizeCharset(declaredCharset);
  if (declared === 'utf-8' || declared === 'windows-1252') {
    return declared === 'utf-8' ? decodeUtf8Strict(bytes) : decodeWindows1252Safe(bytes);
  }
  if (declared === 'utf-16le' || declared === 'utf-16be') {
    const decoder = decoderFor(declared);
    return decoder
      ? decoder.decode(bytes)
      : decodeUtf16Fallback(bytes, declared === 'utf-16le');
  }

  const detected = detectUtf16ByNuls(bytes);
  if (detected) {
    const decoder = decoderFor(detected);
    return decoder ? decoder.decode(bytes) : decodeUtf16Fallback(bytes, detected === 'utf-16le');
  }

  try {
    return decodeUtf8Strict(bytes);
  } catch {
    return decodeWindows1252Safe(bytes);
  }
}

function decodeUtf16Fallback(bytes, littleEndian) {
  let out = '';
  for (let i = 0; i + 1 < bytes.length; i += 2) {
    const code = littleEndian ? bytes[i] | (bytes[i + 1] << 8) : (bytes[i] << 8) | bytes[i + 1];
    out += String.fromCharCode(code);
  }
  return out;
}

function parseStamp(raw) {
  const match = /^(?:(\d+):)?(\d{1,2}):(\d{2})([.,])(\d{1,3})$/.exec(raw.trim());
  if (!match) return null;
  const hours = match[1] ? Number(match[1]) : 0;
  const minutes = Number(match[2]);
  const seconds = Number(match[3]);
  const millis = Number(match[5].padEnd(3, '0'));
  if (minutes > 59 || seconds > 59) return null;
  return ((hours * 60 + minutes) * 60 + seconds) * 1000 + millis;
}

function parseTiming(line) {
  const parts = line.split('-->');
  if (parts.length !== 2) return null;
  const endToken = parts[1].trim().split(/\s+/)[0];
  const start = parseStamp(parts[0]);
  const end = parseStamp(endToken);
  if (start === null || end === null || end < start) return null;
  return { startMs: start, endMs: end };
}

function stripFormattingTags(text) {
  return text
    .replace(/\{\\[^}]*\}/g, '')
    .replace(/<\/?(?:i|b|u|s|em|strong|font|c|v|lang|ruby|rt)\b[^>]*>/gi, '')
    .replace(/<(?:\d{1,2}:)?\d{2}:\d{2}[.,]\d{1,3}>/g, '')
    .replace(/<[^>]*>/g, '')
    .replace(/[ \t]+\n/g, '\n')
    .replace(/\n[ \t]+/g, '\n')
    .trim();
}

function isVttDirective(line, name) {
  return line === name || line.startsWith(`${name} `) || line.startsWith(`${name}\t`);
}

/** Parse SRT or WebVTT text into cues with millisecond times. */
export function parse(text) {
  const normalized = String(text)
    .replace(/^\uFEFF/, '')
    .replace(/\r\n?/g, '\n');
  const blocks = normalized.split(/\n[ \t]*\n(?:[ \t]*\n)*/);
  const cues = [];

  for (const block of blocks) {
    const lines = block
      .split('\n')
      .map((line) => line.trim())
      .filter((line, index, arr) => index > 0 || line.length > 0 || arr.length === 1);
    while (lines.length > 0 && lines[0].length === 0) lines.shift();
    if (lines.length === 0) continue;
    if (
      /^WEBVTT(?:$|[ \t])/i.test(lines[0]) ||
      isVttDirective(lines[0], 'NOTE') ||
      isVttDirective(lines[0], 'STYLE')
    ) {
      continue;
    }

    const timingIndex = lines.findIndex((line) => line.includes('-->'));
    if (timingIndex < 0) continue;
    const timing = parseTiming(lines[timingIndex]);
    if (!timing) continue;
    const cueText = stripFormattingTags(lines.slice(timingIndex + 1).join('\n'));
    if (!cueText) continue;
    cues.push({ startMs: timing.startMs, endMs: timing.endMs, text: cueText });
  }

  cues.sort((a, b) => a.startMs - b.startMs || a.endMs - b.endMs);
  if (cues.length === 0) throw new Error('subtitleEmpty');
  return cues;
}

export function parseBytes(buffer, declaredCharset = null) {
  const text = decode(buffer, declaredCharset);
  if (!text.trim()) throw new Error('subtitleEmpty');
  return parse(text);
}

/** Last cue whose shifted start is at or before atMs, if its shifted end is still open. */
export function activeText(cues, shiftMs, atMs) {
  if (!cues || cues.length === 0) return null;
  let low = 0;
  let high = cues.length - 1;
  let candidate = -1;
  while (low <= high) {
    const mid = (low + high) >> 1;
    if (cues[mid].startMs + shiftMs <= atMs) {
      candidate = mid;
      low = mid + 1;
    } else {
      high = mid - 1;
    }
  }
  if (candidate < 0) return null;
  const cue = cues[candidate];
  return atMs < cue.endMs + shiftMs ? cue.text : null;
}

export function formatShift(ms) {
  const seconds = ms / 1000;
  const sign = seconds < 0 ? '-' : '+';
  return `${sign}${Math.abs(seconds).toFixed(1).replace('.', ',')} s`;
}
