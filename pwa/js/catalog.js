// Site drawer, mirrored from the Android app's Catalog.java.
// Order is deliberate: the first section is the daily driver.

export function site(name, url, note, mirrors = []) {
  return { name, url, note: note || '', mirrors: mirrors || [] };
}

export function header(text) {
  return { header: text, site: null };
}

export function build() {
  return [
    header('4K · AUTO-NEXT · DAGLIGE DRIVERE'),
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
    site('CorsFlix', 'https://watch.corsflix.net/', 'samme skuffe som Rive', [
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
}

/** All sites (no headers), in catalogue order. */
export function allSites() {
  return build().filter((row) => !row.header);
}

/** Live filter over name, note and URL. Empty query returns everything. */
export function filterSites(query) {
  const q = String(query || '').trim().toLowerCase();
  if (!q) return build();
  return build().filter((row) => {
    if (row.header) return true;
    const hay = `${row.name} ${row.note} ${row.url} ${(row.mirrors || []).join(' ')}`.toLowerCase();
    return hay.includes(q);
  });
}

/** [primary URL, ...mirrors] for the mirror picker. */
export function allUrls(siteEntry) {
  return [siteEntry.url, ...(siteEntry.mirrors || [])];
}
