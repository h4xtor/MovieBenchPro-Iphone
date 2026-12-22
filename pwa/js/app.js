import { UI, errorText, formatClock, stateText } from './strings.js';
import { PlayerController } from './player.js';
import * as subtitles from './subtitles.js';
import * as store from './store.js';
import * as catalog from './catalog.js';

const $ = (id) => document.getElementById(id);

const EXTENSION_MIME = {
  mp4: 'video/mp4',
  m4v: 'video/x-m4v',
  mov: 'video/quicktime',
  m3u8: 'application/vnd.apple.mpegurl',
  webm: 'video/webm',
};

const dom = {
  body: document.body,
  navKatalog: $('nav-katalog'),
  katalogSoeg: $('katalog-soeg'),
  katalogListe: $('katalog-liste'),
  katalogTom: $('katalog-tom'),
  katalogRecentSektion: $('katalog-recent-sektion'),
  katalogRecent: $('katalog-recent'),
  katalogTilLink: $('katalog-til-link'),
  navBibliotek: $('nav-bibliotek'),
  navIndstillinger: $('nav-indstillinger'),
  videoFil: $('video-fil'),
  linkForm: $('link-form'),
  linkInput: $('link-input'),
  importFejl: $('import-fejl'),
  tomTekst: $('tom-tekst'),
  historikListe: $('historik-liste'),
  historikTom: $('historik-tom'),
  favoritListe: $('favorit-liste'),
  favoritTom: $('favorit-tom'),
  video: $('video'),
  tekstOverlay: $('tekst-overlay'),
  fejlBanner: $('spiller-fejl'),
  spillerTilbage: $('spiller-tilbage'),
  spilKnap: $('spil-knap'),
  tilbage30: $('tilbage30'),
  frem30: $('frem30'),
  favoritKnap: $('favorit-knap'),
  fuldskaerm: $('fuldskaerm'),
  airplay: $('airplay'),
  tidslinje: $('tidslinje'),
  tidNu: $('tid-nu'),
  tidSamlet: $('tid-samlet'),
  statusTekst: $('status-tekst'),
  filmNavn: $('film-navn'),
  tekstTil: $('tekst-til'),
  tekstMindre: $('tekst-mindre'),
  tekstStoerre: $('tekst-stoerre'),
  tekstTilbage: $('tekst-tilbage'),
  tekstFrem: $('tekst-frem'),
  tekstImport: $('tekst-import'),
  tekstFil: $('tekst-fil'),
  tekstForskydning: $('tekst-forskydning'),
  tekstBesked: $('tekst-besked'),
  standardStoerrelse: $('standard-stoerrelse'),
  ryddata: $('ryddata'),
  ryddataBesked: $('ryddata-besked'),
};

const ui = {
  cues: [],
  shiftMs: 0,
  sizeStep: 1,
  subtitlesEnabled: false,
  subtitleName: '',
  current: null,
  currentFile: null,
  objectUrl: null,
  isFavorite: false,
  durationSeconds: 0,
  lastResumeAt: 0,
  resumeGuardUntil: 0,
  lastError: null,
};

let uiLoadId = 0;

function hashId(prefix, value) {
  let hash = 2166136261;
  for (let i = 0; i < value.length; i += 1) {
    hash ^= value.charCodeAt(i);
    hash = Math.imul(hash, 16777619);
  }
  return `${prefix}${(hash >>> 0).toString(36)}`;
}

function fileId(file) {
  return hashId('fil-', `${file.name}|${file.size}|${file.lastModified}`);
}

function mimeForFile(file) {
  const extension = (file.name.split('.').pop() || '').toLowerCase();
  if (EXTENSION_MIME[extension]) return EXTENSION_MIME[extension];
  return file.type && file.type.startsWith('video/') ? file.type : '';
}

function setView(view) {
  dom.body.dataset.view = view;
  dom.navKatalog?.classList.toggle('aktiv', view === 'katalog');
  dom.navBibliotek.classList.toggle('aktiv', view !== 'indstillinger' && view !== 'katalog');
  dom.navIndstillinger.classList.toggle('aktiv', view === 'indstillinger');
  if (view === 'katalog') renderCatalog();
}

function showImportError(message) {
  dom.importFejl.textContent = message;
  dom.importFejl.hidden = false;
}

function clearImportError() {
  dom.importFejl.textContent = '';
  dom.importFejl.hidden = true;
}

function showPlayerError(message) {
  dom.fejlBanner.textContent = message;
  dom.fejlBanner.hidden = false;
  dom.statusTekst.textContent = stateText('error');
}

function clearPlayerError() {
  dom.fejlBanner.textContent = '';
  dom.fejlBanner.hidden = true;
  ui.lastError = null;
}

function setPlayButton() {
  dom.spilKnap.textContent = dom.video.paused ? UI.play : UI.pause;
}

function updateTimeLabels(ms) {
  dom.tidNu.textContent = formatClock(ms / 1000);
  dom.tidSamlet.textContent = ui.durationSeconds > 0 ? formatClock(ui.durationSeconds) : UI.timeUnknown;
  if (ui.durationSeconds > 0) {
    const value = Math.min(1000, Math.max(0, Math.round((ms / 1000 / ui.durationSeconds) * 1000)));
    if (document.activeElement !== dom.tidslinje) dom.tidslinje.value = String(value);
  } else {
    dom.tidslinje.value = '0';
  }
}

function updateSubtitleOverlay() {
  if (!ui.subtitlesEnabled || ui.cues.length === 0) {
    dom.tekstOverlay.textContent = '';
    return;
  }
  const atMs = Math.floor(dom.video.currentTime * 1000);
  dom.tekstOverlay.textContent = subtitles.activeText(ui.cues, ui.shiftMs, atMs) || '';
}

function sizeLabel(step) {
  return UI.sizeLabels[Math.min(UI.sizeLabels.length - 1, Math.max(0, step))];
}

function updateSubtitleControls() {
  dom.tekstOverlay.dataset.size = String(ui.sizeStep);
  dom.tekstForskydning.textContent = subtitles.formatShift(ui.shiftMs);
  dom.tekstTil.textContent = ui.subtitlesEnabled ? UI.subtitlesOn : UI.subtitlesOff;
  dom.tekstTil.setAttribute('aria-pressed', ui.subtitlesEnabled ? 'true' : 'false');
  dom.tekstBesked.textContent = ui.cues.length === 0
    ? UI.noSubtitles
    : `${UI.subtitlesLoaded}${ui.subtitleName ? `: ${ui.subtitleName}` : ''} — ${sizeLabel(ui.sizeStep)}`;
  dom.standardStoerrelse.value = String(ui.sizeStep);
  updateSubtitleOverlay();
}

function updateFavoriteButton() {
  dom.favoritKnap.textContent = ui.isFavorite ? '★' : '☆';
  dom.favoritKnap.setAttribute('aria-label', ui.isFavorite ? UI.favoriteOn : UI.favorite);
}

function resetSubtitlesForLoad() {
  ui.cues = [];
  ui.subtitleName = '';
  ui.shiftMs = 0;
  updateSubtitleControls();
}

async function preparePlayback({ id, title, src, kind, file = null, mime = '' }) {
  uiLoadId += 1;
  const mine = uiLoadId;
  clearPlayerError();
  clearImportError();
  resetSubtitlesForLoad();
  const previous = ui.objectUrl;
  ui.objectUrl = kind === 'file' ? src : null;
  if (previous && previous !== src) URL.revokeObjectURL(previous);
  ui.current = { id, title, src, kind, mime };
  ui.currentFile = file;
  ui.durationSeconds = 0;
  ui.lastResumeAt = 0;
  const favorite = await store.isFavorite(id);
  if (mine !== uiLoadId) return;
  ui.isFavorite = favorite;
  updateFavoriteButton();
  dom.filmNavn.textContent = title;
  dom.statusTekst.textContent = stateText('connecting');
  setPlayButton();
  setView('spiller');

  const storedShift = await store.getSetting(`shift:${id}`, 0);
  if (mine !== uiLoadId) return;
  ui.shiftMs = Math.min(60000, Math.max(-60000, Number(storedShift) || 0));
  updateSubtitleControls();

  const startMs = await store.getResume(id);
  if (mine !== uiLoadId) return;
  ui.resumeGuardUntil = startMs > 0 ? Date.now() + 2500 : 0;
  player.load({ src, mime, id, title, kind, startMs });
  await store.upsertHistory({
    id,
    title,
    kind,
    src: kind === 'link' ? src : '',
    addedAt: Date.now(),
  });
  await renderLibrary();
}

async function openFile(file) {
  if (!file) return;
  const id = fileId(file);
  const mime = mimeForFile(file);
  const url = URL.createObjectURL(file);
  await preparePlayback({ id, title: file.name, src: url, kind: 'file', file, mime });
}

async function openLink(value) {
  let url;
  try {
    url = new URL(value.trim());
  } catch {
    showImportError(UI.invalidLink);
    return;
  }
  if (url.protocol !== 'http:' && url.protocol !== 'https:') {
    showImportError(UI.invalidLink);
    return;
  }
  const title = url.pathname.split('/').filter(Boolean).pop() || url.hostname;
  await preparePlayback({ id: hashId('link-', url.href), title, src: url.href, kind: 'link' });
}

function renderEntries(list, entries, emptyNode, emptyText) {
  list.replaceChildren();
  for (const entry of entries) {
    const item = document.createElement('li');
    const button = document.createElement('button');
    button.type = 'button';
    button.className = 'film-knap';
    button.dataset.testid = 'bibliotek.film';

    const title = document.createElement('span');
    title.className = 'film-titel';
    title.textContent = entry.title || UI.appName;
    const detail = document.createElement('span');
    detail.className = 'film-detalje';
    detail.textContent = entry.kind === 'link' ? entry.src : UI.chooseFileAgain;
    button.append(title, detail);

    button.addEventListener('click', async () => {
      if (entry.kind === 'link') {
        await openLink(entry.src);
      } else {
        showImportError(UI.chooseFileAgain);
        dom.videoFil.click();
      }
    });
    item.append(button);
    list.append(item);
  }
  emptyNode.textContent = emptyText;
  emptyNode.hidden = entries.length > 0;
}

async function renderLibrary() {
  const history = await store.getHistory();
  const favorites = await store.getFavorites();
  renderEntries(dom.historikListe, history, dom.historikTom, UI.noHistory);
  renderEntries(dom.favoritListe, favorites, dom.favoritTom, UI.noFavorites);
  dom.tomTekst.hidden = history.length > 0 || favorites.length > 0;
}

const player = new PlayerController(dom.video, {
  onState(next, text) {
    dom.statusTekst.textContent = text;
    setPlayButton();
    if (next === 'error' && ui.lastError) showPlayerError(ui.lastError);
  },
  onError(code, message) {
    ui.lastError = message;
    showPlayerError(message);
    dom.statusTekst.textContent = stateText('error');
  },
  onTime(ms) {
    updateTimeLabels(ms);
    const now = Date.now();
    if (ui.current && now >= ui.resumeGuardUntil && now - ui.lastResumeAt > 2000) {
      ui.lastResumeAt = now;
      store.saveResume(ui.current.id, ms);
    }
    updateSubtitleOverlay();
  },
  onDuration(seconds) {
    ui.durationSeconds = seconds;
    updateTimeLabels(dom.video.currentTime * 1000);
  },
});

function setupAirPlay() {
  const hasMethod = typeof dom.video.webkitShowPlaybackTargetPicker === 'function';
  if (!hasMethod) {
    dom.airplay.hidden = true;
    return;
  }
  dom.airplay.hidden = false;
  dom.video.addEventListener('webkitplaybacktargetavailabilitychanged', (event) => {
    dom.airplay.hidden = event.availability === 'not-available';
  });
  dom.airplay.addEventListener('click', () => {
    if (typeof dom.video.webkitShowPlaybackTargetPicker === 'function') {
      dom.video.webkitShowPlaybackTargetPicker();
    }
  });
}

// --- Catalogue (mirrors the Android drawer) ---

function catalogSiteCard(siteEntry) {
  const card = document.createElement('div');
  card.className = 'katalog-kort';
  card.dataset.testid = 'katalog.side';
  const name = document.createElement('div');
  name.className = 'katalog-navn';
  name.textContent = siteEntry.name;
  const note = document.createElement('div');
  note.className = 'katalog-note-lille';
  note.textContent = siteEntry.note || '';
  card.append(name, note);
  if ((siteEntry.mirrors || []).length > 0) {
    const badge = document.createElement('div');
    badge.className = 'katalog-spejl-badge';
    badge.textContent = `${(siteEntry.mirrors || []).length} spejl${
      (siteEntry.mirrors || []).length === 1 ? '' : 'e'
    }`;
    card.append(badge);
  }
  card.addEventListener('click', () => openCatalogSite(siteEntry));
  return card;
}

async function renderCatalog() {
  if (!dom.katalogListe) return;
  const query = dom.katalogSoeg?.value || '';
  const rows = catalog.filterSites(query);
  dom.katalogListe.replaceChildren();
  let visibleSites = 0;
  for (const row of rows) {
    if (row.header) {
      const head = document.createElement('div');
      head.className = 'katalog-sektion';
      head.textContent = row.header;
      dom.katalogListe.append(head);
    } else {
      visibleSites += 1;
      dom.katalogListe.append(catalogSiteCard(row));
    }
  }
  dom.katalogTom.hidden = visibleSites > 0;

  const recentNames = await store.getRecents();
  const byName = new Map(catalog.allSites().map((s) => [s.name, s]));
  const recents = recentNames.map((n) => byName.get(n)).filter(Boolean);
  dom.katalogRecentSektion.hidden = recents.length === 0;
  dom.katalogRecent.replaceChildren();
  for (const siteEntry of recents) {
    const chip = document.createElement('button');
    chip.type = 'button';
    chip.className = 'katalog-recent-chip';
    chip.textContent = siteEntry.name;
    chip.addEventListener('click', () => openCatalogSite(siteEntry));
    dom.katalogRecent.append(chip);
  }
}

function openCatalogSite(siteEntry) {
  const urls = catalog.allUrls(siteEntry);
  store.pushRecent(siteEntry.name);
  if (urls.length === 1) {
    window.open(urls[0], '_blank', 'noopener,noreferrer');
    return;
  }
  // Multiple mirrors: show the primary plus mirrors to pick from.
  const existing = document.getElementById('katalog-spejl');
  if (existing) existing.remove();
  const panel = document.createElement('div');
  panel.id = 'katalog-spejl';
  panel.className = 'katalog-spejl-panel kort';
  const title = document.createElement('h2');
  title.textContent = siteEntry.name;
  panel.append(title);
  urls.forEach((url, index) => {
    const link = document.createElement('a');
    link.className = 'knap katalog-spejl-knap';
    link.href = url;
    link.target = '_blank';
    link.rel = 'noopener noreferrer';
    link.textContent = index === 0 ? `Primær: ${url}` : url;
    panel.append(link);
  });
  const close = document.createElement('button');
  close.type = 'button';
  close.className = 'knap sekundær';
  close.textContent = 'Luk';
  close.addEventListener('click', () => panel.remove());
  panel.append(close);
  dom.katalogListe?.prepend(panel);
  panel.scrollIntoView({ behavior: 'smooth', block: 'start' });
}

function bindEvents() {
  dom.navKatalog?.addEventListener('click', () => setView('katalog'));
  dom.katalogSoeg?.addEventListener('input', () => renderCatalog());
  dom.katalogTilLink?.addEventListener('click', (event) => {
    event.preventDefault();
    setView('bibliotek');
    dom.linkInput?.focus();
  });
  dom.navBibliotek.addEventListener('click', () => setView('bibliotek'));
  dom.navIndstillinger.addEventListener('click', () => setView('indstillinger'));

  dom.videoFil.addEventListener('change', () => {
    const file = dom.videoFil.files?.[0];
    if (file) openFile(file);
    dom.videoFil.value = '';
  });

  dom.linkForm.addEventListener('submit', (event) => {
    event.preventDefault();
    openLink(dom.linkInput.value);
  });

  dom.spillerTilbage.addEventListener('click', () => {
    player.pause();
    setView('bibliotek');
  });

  dom.spilKnap.addEventListener('click', () => player.toggle());
  dom.tilbage30.addEventListener('click', () => player.seekBy(-30000));
  dom.frem30.addEventListener('click', () => player.seekBy(30000));

  dom.tidslinje.addEventListener('input', () => {
    if (ui.durationSeconds > 0) {
      player.seekTo((Number(dom.tidslinje.value) / 1000) * ui.durationSeconds * 1000);
    }
  });

  dom.favoritKnap.addEventListener('click', async () => {
    if (!ui.current) return;
    ui.isFavorite = !ui.isFavorite;
    if (ui.isFavorite) {
      await store.addFavorite({
        id: ui.current.id,
        title: ui.current.title,
        kind: ui.current.kind,
        src: ui.current.kind === 'link' ? ui.current.src : '',
        addedAt: Date.now(),
      });
    } else {
      await store.removeFavorite(ui.current.id);
    }
    updateFavoriteButton();
    await renderLibrary();
  });

  dom.fuldskaerm.addEventListener('click', () => {
    if (typeof dom.video.webkitEnterFullscreen === 'function') {
      try {
        dom.video.webkitEnterFullscreen();
        return;
      } catch {
        // Fall through to the standard fullscreen API.
      }
    }
    const target = dom.video.parentElement || dom.video;
    if (typeof target.requestFullscreen === 'function') {
      target.requestFullscreen().catch(() => {});
    }
  });

  dom.tekstImport.addEventListener('click', () => dom.tekstFil.click());
  dom.tekstFil.addEventListener('change', async () => {
    const file = dom.tekstFil.files?.[0];
    if (!file) return;
    try {
      const buffer = await file.arrayBuffer();
      ui.cues = subtitles.parseBytes(buffer);
      ui.subtitleName = file.name;
      ui.subtitlesEnabled = true;
      dom.tekstBesked.textContent = '';
      updateSubtitleControls();
    } catch (error) {
      ui.cues = [];
      ui.subtitleName = '';
      updateSubtitleControls();
      const code = error?.message === 'subtitleEmpty' ? 'subtitleEmpty' : 'subtitleUnreadable';
      dom.tekstBesked.textContent = errorText(code);
    } finally {
      dom.tekstFil.value = '';
    }
  });

  dom.tekstTil.addEventListener('click', () => {
    ui.subtitlesEnabled = !ui.subtitlesEnabled;
    updateSubtitleControls();
  });

  dom.tekstMindre.addEventListener('click', async () => {
    ui.sizeStep = Math.max(0, ui.sizeStep - 1);
    await store.setSetting('size', ui.sizeStep);
    updateSubtitleControls();
  });

  dom.tekstStoerre.addEventListener('click', async () => {
    ui.sizeStep = Math.min(3, ui.sizeStep + 1);
    await store.setSetting('size', ui.sizeStep);
    updateSubtitleControls();
  });

  const shiftBy = async (delta) => {
    ui.shiftMs = Math.min(60000, Math.max(-60000, ui.shiftMs + delta));
    if (ui.current) await store.setSetting(`shift:${ui.current.id}`, ui.shiftMs);
    updateSubtitleControls();
  };
  dom.tekstTilbage.addEventListener('click', () => shiftBy(-100));
  dom.tekstFrem.addEventListener('click', () => shiftBy(100));

  dom.standardStoerrelse.addEventListener('change', async () => {
    ui.sizeStep = Math.min(3, Math.max(0, Number(dom.standardStoerrelse.value) || 0));
    await store.setSetting('size', ui.sizeStep);
    updateSubtitleControls();
  });

  dom.ryddata.addEventListener('click', async () => {
    if (!window.confirm(UI.clearDataConfirm)) return;
    await store.clearAll();
    await renderLibrary();
    dom.ryddataBesked.textContent = UI.dataCleared;
  });

  document.addEventListener('visibilitychange', () => {
    if (document.visibilityState === 'hidden' && ui.current) {
      store.saveResume(ui.current.id, dom.video.currentTime * 1000);
      player.pause();
    }
  });

  document.addEventListener('keydown', (event) => {
    if (dom.body.dataset.view !== 'spiller') return;
    if (event.ctrlKey || event.metaKey || event.altKey) return;
    const active = document.activeElement;
    const tag = active?.tagName;
    if (tag === 'INPUT' || tag === 'SELECT' || tag === 'TEXTAREA' || active?.isContentEditable) return;
    if (event.key === ' ' || event.code === 'Space') {
      event.preventDefault();
      player.toggle();
    } else if (event.key === 'ArrowLeft') {
      player.seekBy(-30000);
    } else if (event.key === 'ArrowRight') {
      player.seekBy(30000);
    }
  });

  dom.video.addEventListener('seeked', () => {
    if (!ui.current) return;
    if (Date.now() < ui.resumeGuardUntil && dom.video.currentTime < 0.5) return;
    ui.lastResumeAt = Date.now();
    store.saveResume(ui.current.id, Math.max(0, Math.floor(dom.video.currentTime * 1000)));
  });

  window.addEventListener('beforeunload', () => {
    if (ui.objectUrl) URL.revokeObjectURL(ui.objectUrl);
    if (ui.current) store.saveResume(ui.current.id, dom.video.currentTime * 1000);
  });
}

async function init() {
  bindEvents();
  setupAirPlay();
  ui.sizeStep = Math.min(3, Math.max(0, Number(await store.getSetting('size', 1)) || 0));
  updateSubtitleControls();
  await renderLibrary();
  if ('serviceWorker' in navigator) {
    navigator.serviceWorker.register('./sw.js').catch(() => {});
  }
}

init();
