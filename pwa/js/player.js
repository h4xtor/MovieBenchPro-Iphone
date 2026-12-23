import { ERRORS, stateText } from './strings.js';

const LOAD_TIMEOUT_MS = 12000;
const MAX_RETRIES = 3;

const MEDIA_ERROR_CODES = {
  1: 'fileUnreadable',
  2: 'networkFailed',
  3: 'unsupportedFormat',
  4: 'unsupportedFormat',
};

function isRemote(src) {
  return /^https?:\/\//i.test(src);
}

/** State machine around one <video> element. Every async result carries its load id. */
export class PlayerController {
  constructor(video, handlers = {}) {
    this.video = video;
    this.handlers = handlers;
    this.session = 0;
    this.state = 'idle';
    this.retries = 0;
    this.userPaused = false;
    this.wasPlayingOnStall = false;
    this.loadTimer = null;
    this.reconnectTimer = null;
    this.current = null;
    this.bindEvents();
  }

  bindEvents() {
    const v = this.video;
    v.addEventListener('canplay', () => this.onCanPlay());
    v.addEventListener('playing', () => this.onPlaying());
    v.addEventListener('pause', () => this.onPauseEvent());
    v.addEventListener('seeking', () => this.setState('seeking'));
    v.addEventListener('seeked', () => this.setState(v.paused ? 'paused' : 'playing'));
    v.addEventListener('timeupdate', () => this.emitTime());
    v.addEventListener('durationchange', () => this.emitDuration());
    v.addEventListener('ended', () => this.setState('stopped'));
    v.addEventListener('stalled', () => this.handleStall());
    v.addEventListener('error', () => this.onMediaError());
  }

  setState(next) {
    if (this.state === next) return;
    this.state = next;
    this.handlers.onState?.(next, stateText(next));
  }

  clearTimers() {
    clearTimeout(this.loadTimer);
    clearTimeout(this.reconnectTimer);
    this.loadTimer = null;
    this.reconnectTimer = null;
  }

  emitTime() {
    if (!this.current) return;
    const ms = Math.max(0, Math.floor(this.video.currentTime * 1000));
    this.handlers.onTime?.(ms, this.current);
  }

  emitDuration() {
    const seconds = this.video.duration;
    this.handlers.onDuration?.(Number.isFinite(seconds) ? seconds : 0);
  }

  fail(code) {
    this.clearTimers();
    this.setState('error');
    this.handlers.onError?.(code, ERRORS[code]);
  }

  /**
   * @param {{src: string, mime?: string, id?: string, title?: string, kind?: string,
   *          startMs?: number, declaredCharset?: string}} options
   */
  load(options) {
    const { src, mime = '', id = src, title = '', kind = 'link', startMs = 0 } = options;
    this.session += 1;
    const mine = this.session;
    this.clearTimers();
    this.retries = 0;
    this.userPaused = false;
    this.wasPlayingOnStall = false;
    this.current = { src, id, title, kind };

    if (mime && !this.video.canPlayType(mime)) {
      this.fail('unsupportedFormat');
      return;
    }
    if (/\.m3u8(?:\?|$)/i.test(src) && !this.video.canPlayType('application/vnd.apple.mpegurl')) {
      this.fail('unsupportedFormat');
      return;
    }

    this.setState(kind === 'link' ? 'connecting' : 'loading');
    this.handlers.onDuration?.(0);
    this.handlers.onTime?.(startMs, this.current);
    this.video.pause();

    if (Number.isFinite(startMs) && startMs > 0) {
      const targetSeconds = startMs / 1000;
      const cleanup = () => {
        this.video.removeEventListener('loadedmetadata', applyStart);
        this.video.removeEventListener('canplay', applyStart);
        this.video.removeEventListener('loadeddata', applyStart);
      };
      const applyStart = () => {
        if (mine !== this.session) {
          cleanup();
          return;
        }
        try {
          if (Math.abs(this.video.currentTime - targetSeconds) > 0.5) {
            this.video.currentTime = targetSeconds;
          }
        } catch {
          // A source without seekable metadata simply starts at zero.
        }
        if (Math.abs(this.video.currentTime - targetSeconds) <= 0.5) {
          cleanup();
        }
      };
      this.video.addEventListener('loadedmetadata', applyStart);
      this.video.addEventListener('loadeddata', applyStart);
      this.video.addEventListener('canplay', applyStart);
    }

    try {
      this.video.src = src;
      this.video.load();
    } catch {
      this.fail('fileUnreadable');
      return;
    }

    this.armLoadTimer(mine);
  }

  armLoadTimer(mine) {
    clearTimeout(this.loadTimer);
    this.loadTimer = setTimeout(() => {
      if (mine !== this.session) return;
      if (!['loading', 'connecting', 'reconnecting'].includes(this.state)) return;
      if (this.retries >= MAX_RETRIES) {
        this.fail('networkFailed');
        return;
      }
      this.retries += 1;
      this.setState('reconnecting');
      try {
        this.video.load();
      } catch {
        this.fail('networkFailed');
        return;
      }
      this.armLoadTimer(mine);
    }, LOAD_TIMEOUT_MS);
  }

  onCanPlay() {
    clearTimeout(this.loadTimer);
    if (this.state === 'error' || this.state === 'stopped') return;
    const resumePlayback = this.state === 'reconnecting' && this.wasPlayingOnStall && !this.userPaused;
    this.retries = 0;
    this.wasPlayingOnStall = false;
    this.setState('paused');
    this.emitDuration();
    if (resumePlayback) this.play();
  }

  onPlaying() {
    clearTimeout(this.loadTimer);
    clearTimeout(this.reconnectTimer);
    this.setState('playing');
    this.emitDuration();
  }

  onPauseEvent() {
    if (this.state === 'reconnecting' || this.state === 'error' || this.state === 'stopped') return;
    if (this.state === 'playing' || this.state === 'seeking') {
      this.setState('paused');
    }
  }

  handleStall() {
    const mine = this.session;
    if (this.userPaused) return;
    if (!['playing', 'seeking'].includes(this.state)) return;
    if (this.retries >= MAX_RETRIES) {
      this.fail('networkFailed');
      return;
    }
    this.retries += 1;
    this.wasPlayingOnStall = true;
    this.setState('reconnecting');
    clearTimeout(this.reconnectTimer);
    this.reconnectTimer = setTimeout(() => {
      if (mine !== this.session || this.state !== 'reconnecting') return;
      const attempt = this.video.play();
      if (attempt && typeof attempt.catch === 'function') {
        attempt.catch(() => this.fail('networkFailed'));
      }
    }, 600);
  }

  onMediaError() {
    if (this.state === 'error') return;
    const code = this.video.error?.code ?? 4;
    let mapped = MEDIA_ERROR_CODES[code] || 'unsupportedFormat';
    if (code === 4 && this.current && isRemote(this.current.src)) mapped = 'httpError';
    this.fail(mapped);
  }

  async play() {
    if (!this.current || this.state === 'error') return;
    this.userPaused = false;
    try {
      await this.video.play();
    } catch (error) {
      if (error && error.name === 'AbortError') return;
      if (this.state !== 'error') this.fail('networkFailed');
    }
  }

  pause() {
    if (!this.current) return;
    this.userPaused = true;
    this.video.pause();
    this.setState('paused');
  }

  toggle() {
    if (this.video.paused) this.play();
    else this.pause();
  }

  seekTo(ms) {
    if (!this.current || this.state === 'error') return;
    const duration = this.video.duration;
    let target = Math.max(0, ms);
    if (Number.isFinite(duration)) target = Math.min(target, Math.max(0, (duration - 0.05) * 1000));
    try {
      this.video.currentTime = target / 1000;
    } catch {
      return;
    }
    this.setState(this.video.paused ? 'paused' : 'seeking');
  }

  seekBy(deltaMs) {
    this.seekTo(this.video.currentTime * 1000 + deltaMs);
  }

  stop() {
    this.session += 1;
    this.clearTimers();
    this.userPaused = true;
    this.video.pause();
    this.video.removeAttribute('src');
    this.video.load();
    this.current = null;
    this.setState('stopped');
  }
}
