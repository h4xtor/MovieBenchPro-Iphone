// Catalogue for the Katalog view. catalog.json is the source of truth and
// mirrors the Android app's Catalog.java row for row.
//
// The embedded rows below keep the synchronous legacy exports (build,
// allSites, filterSites, allUrls) working for consumers that cannot await
// loadCatalog(). Keep them identical to catalog.json.

import * as store from './store.js';

const RECENTS_KEY = 'recents';
const RECENTS_LIMIT = 12;
const CATALOG_URL = new URL('../catalog.json', import.meta.url).href;

// Original headings stay exactly as in Catalog.java. The Danish gloss is an
// extra, non-replacing label beside the one English heading.
const SECTION_GLOSS = new Map([
  ['4K · AUTO-NEXT · DAILY DRIVERS', 'DAGLIGE DRIVERE'],
]);

const COLUMN_BREAKPOINTS = [
  { query: '(min-width: 1200px)', columns: '5' },
  { query: '(min-width: 900px)', columns: '4' },
  { query: '(min-width: 600px)', columns: '3' },
];

export function site(name, url, note, mirrors = []) {
  return { name, url, note: note || '', mirrors: mirrors || [] };
}

export function header(text) {
  return { header: text };
}

export const EMBEDDED_ROWS = [
  header('4K · AUTO-NEXT · DAILY DRIVERS'),
  site('Movy', 'https://www.movy.sx/', '4K · auto-next · watchlists'),
  site('Cinejoy', 'https://cinejoy.pk/', 'film · serier · anime · auto-next'),
  site('7Movies', 'https://7movies.ac/', '4K · anime · auto-next', [
    'https://7movies.ws/',
    'https://7domains.fans/',
  ]),
  site('Atlantic', 'https://atlantic.bz/', '4K · auto-next', ['https://fprime.at/']),
  site('ShuttleTV', 'https://shuttletv.pk/', 'ren aggregator · eget player', [
    'https://shuttletv.cr/',
    'https://shuttletv.su/',
    'https://shuttletv.me/',
  ]),
  site('FlyStream', 'https://flystream.net/', '4K · auto-next'),
  site('Vivarium', 'https://vivarium.su/', '4K · auto-next'),
  site('CorsFlix', 'https://watch.corsflix.net/', 'samme skuff som Rive', [
    'https://corsflix.net/',
    'https://watch.corsflix.dpdns.org/',
  ]),
  site('Flixer', 'https://flixer.gd/', 'auto-next', [
    'https://flixer.su/',
    'https://flixer.cx/',
    'https://hexa.su/',
  ]),

  header('FLERE I SAMME SKUFFE'),
  site('MeowTV', 'https://meowtv.ru/', 'anime · serier', ['https://flickystream.mov/']),
  site('SweetFox', 'https://sweetfox.app/', 'aggregator', ['https://67movies.st/']),
  site('ArrowTV', 'https://arrowtv.net/', 'anime · serier', ['https://www.cinezo.st/']),
  site('Ghostflix', 'https://ghostflix.st/', 'invite-baseret', ['https://redflix.one/']),
  site('dulo', 'https://dulo.mov/', '4K · auto-next'),
  site('BingeBang', 'https://bingebang.st/', '4K · auto-next'),
  site('Nexa', 'https://nexa.mov/', '4K'),
  site('Reelix', 'https://reelix.ac/', 'auto-next', ['https://coreflix.tv/']),

  header('P-STREAM FORKS · EGNE KILDER'),
  site('Cinecat', 'https://cinecat.eu/', '4K'),
  site('Aether', 'https://aether.st/', '4K', ['https://aether.cx/', 'https://aether.ist/']),
  site('kstream', 'https://kdesa.stream/', 'mirror: kdesa.app', ['https://kdesa.app/']),
  site('Cinefork', 'https://cinefork.net/', '4K'),
  site('StreamWatch', 'https://streamwatch.online/', 'P-Stream', [
    'https://pstream.site/',
    'https://streamwatch.pages.dev/',
  ]),
  site(
    'P-Stream kilder (GitHub)',
    'https://github.com/fmhy/edit/blob/main/docs/.vitepress/notes/movie-web-sources.md',
    'kopiér source-lister herfra',
  ),

  header('DEDICATED SERVER · STABILT PLAYER'),
  site('Cno', 'https://cno.to/', 'beta: beta.cno.to', ['https://beta.cno.to/']),
  site('PressPlay', 'https://pressplayx.to/', 'dedicated player'),
  site('Flixtrz', 'https://flixtrz.com/', 'auto-next'),
  site('CyberMovies', 'https://cybermovies.ru/', 'auto-next'),
  site('Q62', 'https://q62flix.ws/', 'film · serier'),
];

/** Normalise raw JSON or row lists into Catalog.java's header/site row shape. */
export function normalizeCatalog(raw) {
  const source = Array.isArray(raw) ? raw : Array.isArray(raw?.rows) ? raw.rows : [];
  const rows = [];
  for (const row of source) {
    if (!row || typeof row !== 'object') continue;
    if (typeof row.header === 'string' && typeof row.name !== 'string') {
      rows.push({ header: row.header });
      continue;
    }
    if (typeof row.name !== 'string' || typeof row.url !== 'string') continue;
    const mirrors = Array.isArray(row.mirrors)
      ? row.mirrors.filter((mirror) => typeof mirror === 'string' && mirror.length > 0)
      : [];
    rows.push(site(row.name, row.url, typeof row.note === 'string' ? row.note : '', mirrors));
  }
  return rows;
}

function siteMatches(siteEntry, query) {
  const haystack = [
    siteEntry.name,
    siteEntry.note,
    siteEntry.url,
    ...siteEntry.mirrors,
  ]
    .join(' ')
    .toLowerCase();
  return haystack.includes(query);
}

/**
 * Filter rows by query over name, note, URL and mirror URLs. A non-empty query
 * hides sections with no matching sites; an empty query returns every row.
 */
export function filterCatalogRows(rows, query) {
  const normalized = normalizeCatalog(rows);
  const q = String(query ?? '').trim().toLowerCase();
  if (!q) return normalized;

  const sections = [];
  let current = null;
  for (const row of normalized) {
    if (row.header) {
      current = { header: row.header, sites: [] };
      sections.push(current);
    } else {
      if (!current) {
        current = { header: null, sites: [] };
        sections.push(current);
      }
      current.sites.push(row);
    }
  }

  const result = [];
  for (const section of sections) {
    const matched = section.sites.filter((siteEntry) => siteMatches(siteEntry, q));
    if (matched.length === 0) continue;
    if (section.header) result.push({ header: section.header });
    result.push(...matched);
  }
  return result;
}

let catalogPromise = null;

/** Fetch catalog.json once and cache the normalised rows for the session. */
export function loadCatalog() {
  if (!catalogPromise) {
    catalogPromise = fetch(CATALOG_URL)
      .then((response) => {
        if (!response.ok) {
          throw new Error(`Kunne ikke hente kataloget (HTTP ${response.status})`);
        }
        return response.json();
      })
      .then((raw) => normalizeCatalog(raw))
      .catch((error) => {
        catalogPromise = null;
        throw error;
      });
  }
  return catalogPromise;
}

/** All rows (headers and sites) from the embedded copy, in catalogue order. */
export function build() {
  return filterCatalogRows(EMBEDDED_ROWS, '');
}

/** All sites (no headers), in catalogue order. */
export function allSites() {
  return build().filter((row) => !row.header);
}

function legacyHeading(text) {
  const gloss = SECTION_GLOSS.get(text);
  return gloss ? `${text} · ${gloss}` : text;
}

/**
 * Legacy synchronous filter kept for app.js. New code should call
 * loadCatalog() + renderCatalog().
 */
export function filterSites(query) {
  return filterCatalogRows(EMBEDDED_ROWS, query).map((row) =>
    row.header ? { header: legacyHeading(row.header) } : row
  );
}

/** [primary URL, ...mirrors] for the mirror picker. */
export function allUrls(siteEntry) {
  if (!siteEntry) return [];
  return [siteEntry.url, ...(siteEntry.mirrors || [])].filter(
    (url) => typeof url === 'string' && url.length > 0
  );
}

// --- Recents -------------------------------------------------------------

async function readRecents() {
  const [shared, dedicated] = await Promise.all([
    store.getSetting(RECENTS_KEY, []).catch(() => []),
    typeof store.getRecents === 'function' ? store.getRecents().catch(() => []) : [],
  ]);
  // The ordered setting list wins; the recents store is merged in for entries
  // written by the legacy app.js path.
  const merged = [];
  const seen = new Set();
  for (const list of [shared, dedicated]) {
    if (!Array.isArray(list)) continue;
    for (const name of list) {
      if (typeof name !== 'string' || name.length === 0 || seen.has(name)) continue;
      seen.add(name);
      merged.push(name);
    }
  }
  return merged.slice(0, RECENTS_LIMIT);
}

async function recordRecent(name) {
  const current = await readRecents();
  const next = [name, ...current.filter((existing) => existing !== name)].slice(0, RECENTS_LIMIT);
  // Recents are convenience state; failing to persist must not stop a site opening.
  await store.setSetting(RECENTS_KEY, next).catch(() => {});
}

// --- Rendering -----------------------------------------------------------

const controllers = new WeakMap();
let activeChooser = null;

function addListener(cleanups, target, type, handler, options) {
  target.addEventListener(type, handler, options);
  cleanups.push(() => target.removeEventListener(type, handler, options));
}

function buildSkeleton(doc, container) {
  const search = doc.createElement('input');
  search.type = 'search';
  search.className = 'katalog-soeg';
  search.autocomplete = 'off';
  search.placeholder = 'Søg efter side';
  search.setAttribute('aria-label', 'Søg i kataloget');
  search.dataset.testid = 'katalog.soeg';

  const recentsSection = doc.createElement('section');
  recentsSection.className = 'kort katalog-recent-sektion';
  recentsSection.hidden = true;
  const recentsHeading = doc.createElement('h2');
  recentsHeading.textContent = 'Senest brugte';
  const recentsBox = doc.createElement('div');
  recentsBox.className = 'katalog-recent';
  recentsBox.dataset.testid = 'katalog.recents';
  recentsSection.append(recentsHeading, recentsBox);

  const list = doc.createElement('div');
  list.className = 'katalog-liste';
  list.dataset.testid = 'katalog.liste';

  const empty = doc.createElement('p');
  empty.className = 'tom-tekst';
  empty.dataset.testid = 'katalog.tom';
  empty.hidden = true;
  empty.textContent = 'Ingen sider matcher søgningen.';

  container.replaceChildren(search, recentsSection, list, empty);
  return { list, search, recentsBox, recentsSection, empty };
}

function findSkeleton(container, doc) {
  const listSelector = '[data-testid="katalog.liste"], #katalog-liste';
  const ownList = container.matches?.(listSelector)
    ? container
    : container.querySelector?.(listSelector);
  if (!ownList) return null;

  const own = (selector, fallbackSelector) =>
    container.querySelector?.(selector) || doc.querySelector?.(fallbackSelector);

  return {
    list: ownList,
    search: own('[data-testid="katalog.soeg"], #katalog-soeg', '[data-testid="katalog.soeg"], #katalog-soeg'),
    recentsBox: own('[data-testid="katalog.recents"], #katalog-recent', '[data-testid="katalog.recents"], #katalog-recent'),
    recentsSection:
      own('[data-testid="katalog.recents"], #katalog-recent', '[data-testid="katalog.recents"], #katalog-recent')
        ?.closest('section') ||
      doc.getElementById('katalog-recent-sektion'),
    empty: own('[data-testid="katalog.tom"], #katalog-tom', '[data-testid="katalog.tom"], #katalog-tom'),
  };
}

function sectionHeadingNode(doc, text) {
  const heading = doc.createElement('h2');
  heading.className = 'katalog-sektion';
  heading.dataset.testid = 'katalog.sektion';

  const title = doc.createElement('span');
  title.className = 'katalog-sektion-titel';
  title.textContent = text;
  heading.append(title);

  const gloss = SECTION_GLOSS.get(text);
  if (gloss) {
    const danish = doc.createElement('span');
    danish.className = 'katalog-sektion-dansk';
    danish.textContent = gloss;
    heading.append(danish);
  }
  return heading;
}

function siteCardNode(doc, siteEntry, onActivate) {
  const card = doc.createElement('button');
  card.type = 'button';
  card.className = 'katalog-kort';
  card.dataset.testid = 'katalog.side';
  card.dataset.site = siteEntry.name;

  const name = doc.createElement('span');
  name.className = 'katalog-navn';
  name.textContent = siteEntry.name;

  const note = doc.createElement('span');
  note.className = 'katalog-note-lille';
  note.textContent = siteEntry.note || '';

  card.append(name, note);

  const mirrorCount = siteEntry.mirrors.length;
  if (mirrorCount > 0) {
    const badge = doc.createElement('span');
    badge.className = 'katalog-spejl-badge';
    badge.textContent = `${mirrorCount} spejl${mirrorCount === 1 ? '' : 'e'}`;
    card.append(badge);
  }

  card.addEventListener('click', () => onActivate(card));
  return card;
}

function openMirrorChooser({ doc, siteEntry, urls, trigger, onPick }) {
  if (activeChooser) activeChooser.close();

  const overlay = doc.createElement('div');
  overlay.className = 'katalog-spejl-overlay';

  const panel = doc.createElement('div');
  panel.className = 'katalog-spejl-panel kort';
  panel.dataset.testid = 'katalog.spejl';
  panel.setAttribute('role', 'dialog');
  panel.setAttribute('aria-modal', 'true');

  const heading = doc.createElement('h2');
  heading.className = 'katalog-spejl-titel';
  heading.id = `katalog-spejl-titel-${Date.now().toString(36)}`;
  heading.textContent = siteEntry.name;
  panel.setAttribute('aria-labelledby', heading.id);

  const hint = doc.createElement('p');
  hint.className = 'katalog-spejl-hint';
  hint.textContent = 'Vælg en kilde. Den åbner i en ny fane.';

  const choices = doc.createElement('div');
  choices.className = 'katalog-spejl-valg';

  const cleanups = [];
  let closed = false;

  function close() {
    if (closed) return;
    closed = true;
    for (const off of cleanups.splice(0)) off();
    doc.removeEventListener('keydown', onKeyDown, true);
    overlay.remove();
    if (activeChooser && activeChooser.overlay === overlay) activeChooser = null;
    if (trigger && trigger.isConnected && typeof trigger.focus === 'function') {
      trigger.focus({ preventScroll: true });
    }
  }

  function onKeyDown(event) {
    if (event.key === 'Escape') {
      event.preventDefault();
      close();
    }
  }

  urls.forEach((url, index) => {
    const link = doc.createElement('a');
    link.className = 'knap katalog-spejl-knap';
    link.href = url;
    link.target = '_blank';
    link.rel = 'noopener noreferrer';
    link.dataset.testid = 'katalog.spejl-link';
    link.textContent = index === 0 ? `Primær · ${url}` : url;
    addListener(cleanups, link, 'click', (event) => {
      event.preventDefault();
      close();
      onPick(url);
    });
    choices.append(link);
  });

  const closeButton = doc.createElement('button');
  closeButton.type = 'button';
  closeButton.className = 'knap sekundær';
  closeButton.dataset.testid = 'katalog.spejl-luk';
  closeButton.textContent = 'Luk';
  addListener(cleanups, closeButton, 'click', close);

  addListener(cleanups, overlay, 'click', (event) => {
    if (event.target === overlay) close();
  });

  panel.append(heading, hint, choices, closeButton);
  overlay.append(panel);
  doc.addEventListener('keydown', onKeyDown, true);
  doc.body.append(overlay);
  activeChooser = { overlay, close };

  const firstChoice = choices.querySelector('a');
  if (firstChoice) firstChoice.focus({ preventScroll: true });
}

/**
 * Render the catalogue into `container` (the Katalog view, its list element,
 * or a bare element that gets a complete skeleton). Returns a controller with
 * refresh(), refreshRecents() and destroy().
 *
 * options:
 *   query     initial search text (used when the search field is empty)
 *   recents   array of recent site names to use instead of the stored list
 *   onOpen    called as (siteEntry, url) after a URL is opened
 */
export function renderCatalog(container, catalog, options = {}) {
  if (!container) throw new TypeError('renderCatalog kræver et container-element');

  const previous = controllers.get(container);
  if (previous) previous.destroy();

  const doc = container.ownerDocument || document;
  const win = doc.defaultView || window;
  const rows = normalizeCatalog(catalog ?? EMBEDDED_ROWS);
  const cleanups = [];
  let destroyed = false;

  const found = findSkeleton(container, doc);
  const parts = found || buildSkeleton(doc, container);
  const { list, search, recentsBox, empty } = parts;
  const recentsSection =
    parts.recentsSection || recentsBox?.closest('section') || doc.getElementById('katalog-recent-sektion');

  list.classList.add('katalog-liste');
  list.dataset.testid = 'katalog.liste';
  if (recentsBox) {
    recentsBox.classList.add('katalog-recent');
    recentsBox.dataset.testid = 'katalog.recents';
  }

  const useProvidedRecents = Array.isArray(options.recents);
  let providedRecents = useProvidedRecents ? options.recents.slice() : null;

  const openUrl = (siteEntry, url) => {
    if (!url) return;
    // window.open stays synchronous inside the user's tap so popup blockers allow it.
    win.open(url, '_blank', 'noopener,noreferrer');
    if (typeof options.onOpen === 'function') options.onOpen(siteEntry, url);
    const remembered = useProvidedRecents
      ? Promise.resolve(
          (providedRecents = [siteEntry.name, ...providedRecents.filter((n) => n !== siteEntry.name)].slice(
            0,
            RECENTS_LIMIT
          ))
        )
      : recordRecent(siteEntry.name);
    void remembered.then(refreshRecents).catch(() => {});
  };

  const handleSite = (siteEntry, trigger) => {
    const urls = allUrls(siteEntry);
    if (urls.length <= 1) {
      openUrl(siteEntry, urls[0] || siteEntry.url);
      return;
    }
    openMirrorChooser({
      doc,
      siteEntry,
      urls,
      trigger,
      onPick: (url) => openUrl(siteEntry, url),
    });
  };

  const paint = (rawQuery) => {
    if (destroyed) return;
    const filtered = filterCatalogRows(rows, rawQuery);
    const fragment = doc.createDocumentFragment();
    let visibleSites = 0;
    for (const row of filtered) {
      if (row.header) {
        fragment.append(sectionHeadingNode(doc, row.header));
      } else {
        visibleSites += 1;
        fragment.append(siteCardNode(doc, row, (card) => handleSite(row, card)));
      }
    }
    list.replaceChildren(fragment);
    if (empty) empty.hidden = visibleSites > 0;
    list.dataset.tom = visibleSites === 0 ? 'true' : 'false';
  };

  async function refreshRecents() {
    if (!recentsBox || destroyed) return;
    let names;
    if (useProvidedRecents) {
      names = providedRecents;
    } else {
      try {
        names = await readRecents();
      } catch {
        names = [];
      }
    }
    if (destroyed) return;

    const sitesByName = new Map(rows.filter((row) => !row.header).map((row) => [row.name, row]));
    const seen = new Set();
    const recentSites = [];
    for (const name of names || []) {
      const siteEntry = sitesByName.get(name);
      if (!siteEntry || seen.has(siteEntry.name)) continue;
      seen.add(siteEntry.name);
      recentSites.push(siteEntry);
    }

    const fragment = doc.createDocumentFragment();
    for (const siteEntry of recentSites) {
      const chip = doc.createElement('button');
      chip.type = 'button';
      chip.className = 'katalog-recent-chip';
      chip.dataset.testid = 'katalog.recent-chip';
      chip.textContent = siteEntry.name;
      chip.addEventListener('click', () => handleSite(siteEntry, chip));
      fragment.append(chip);
    }
    recentsBox.replaceChildren(fragment);
    if (recentsSection) recentsSection.hidden = recentSites.length === 0;
  }

  // Responsive column count: 2 <600px, 3 from 600px, 4 from 900px, 5 from 1200px.
  const mediaQueries = [];
  const applyColumns = () => {
    let columns = '2';
    for (const breakpoint of mediaQueries) {
      if (breakpoint.mql.matches) {
        columns = breakpoint.columns;
        break;
      }
    }
    list.dataset.kolonner = columns;
  };
  for (const breakpoint of COLUMN_BREAKPOINTS) {
    if (typeof win.matchMedia !== 'function') break;
    const mql = win.matchMedia(breakpoint.query);
    const onChange = () => applyColumns();
    if (typeof mql.addEventListener === 'function') {
      mql.addEventListener('change', onChange);
      cleanups.push(() => mql.removeEventListener('change', onChange));
    } else if (typeof mql.addListener === 'function') {
      mql.addListener(onChange);
      cleanups.push(() => mql.removeListener(onChange));
    }
    mediaQueries.push({ mql, columns: breakpoint.columns });
  }
  applyColumns();

  if (search) {
    if (options.query && !search.value) search.value = String(options.query);
    addListener(cleanups, search, 'input', () => paint(search.value));
  }

  paint(search ? search.value : options.query || '');
  void refreshRecents();

  const controller = {
    refresh() {
      paint(search ? search.value : '');
    },
    refreshRecents,
    destroy() {
      destroyed = true;
      for (const off of cleanups.splice(0)) off();
      if (controllers.get(container) === controller) controllers.delete(container);
    },
  };
  controllers.set(container, controller);
  return controller;
}
