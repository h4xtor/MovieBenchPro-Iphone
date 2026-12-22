// All user-visible copy lives here. Every string is Danish.

export const STATES = Object.freeze({
  idle: 'Klar',
  connecting: 'Forbinder…',
  loading: 'Indlæser…',
  playing: 'Afspiller',
  paused: 'Pause',
  seeking: 'Spoler',
  reconnecting: 'Genforbinder…',
  stopped: 'Stoppet',
  error: 'Fejl',
});

export const ERRORS = Object.freeze({
  unsupportedFormat: 'Formatet kan ikke afspilles. Prøv en MP4-, MOV- eller HLS-fil.',
  fileUnreadable: "Filen kunne ikke åbnes. Kontrollér, at den stadig findes.",
  networkFailed: "Kunne ikke hente videoen. Kontrollér dit netværk.",
  httpError: "Serveren svarede med en fejl. Linket virker ikke.",
  subtitleUnreadable: "Tekstfilen kunne ikke læses. Prøv en anden fil.",
  subtitleEmpty: "Der var ingen tekstlinjer i filen.",
  castNotFound: "Der blev ikke fundet nogen TV på netværket.",
  castFailed: "Kunne ikke forbinde til TV'et efter tre forsøg.",
  castLost: "Forbindelsen til TV'et blev afbrudt.",
  castNoSubtitle: "TV'et kunne ikke vise tekstsporet.",
  localServerFailed: "Kunne ikke dele filen med TV'et.",
  subtitleSearchFailed: "Søgningen gav intet. Kontrollér din nøgle og dit netværk.",
});

export const UI = Object.freeze({
  appName: 'MovieBenchPro',
  tagline: 'Dine film, på din enhed. Intet forlader telefonen.',
  tabBibliotek: 'Bibliotek',
  tabIndstillinger: 'Indstillinger',
  openVideo: 'Åbn video',
  openLink: 'Åbn link',
  linkPlaceholder: 'Indsæt videolink (http eller https)',
  invalidLink: 'Indtast et gyldigt link, der begynder med http eller https.',
  emptyLibrary: 'Ingen film endnu. Åbn en video eller indsæt et link for at komme i gang.',
  history: 'Historik',
  favorites: 'Favoritter',
  noHistory: 'Ingen film set endnu.',
  noFavorites: 'Ingen favoritter endnu. Tryk på stjernen i afspilleren for at gemme en film.',
  back: 'Tilbage',
  backToLibrary: 'Bibliotek',
  play: 'Afspil',
  pause: 'Pause',
  back30: '−30 s',
  forward30: '+30 s',
  fullscreen: 'Fuldskærm',
  airplay: 'AirPlay',
  favorite: 'Favorit',
  favoriteOn: 'Favorit ✓',
  subtitles: 'Tekst',
  subtitlesOn: 'Tekst: til',
  subtitlesOff: 'Tekst: fra',
  smallerText: 'Mindre tekst',
  largerText: 'Større tekst',
  shiftBack: 'Tekst tilbage 0,1 sekund',
  shiftForward: 'Tekst frem 0,1 sekund',
  loadSubtitles: 'Indlæs tekst',
  noSubtitles: 'Ingen tekst indlæst',
  subtitlesLoaded: 'Tekst indlæst',
  chooseFileAgain: 'Vælg filen igen for at fortsætte hvor du slap.',
  settingsTitle: 'Indstillinger',
  defaultTextSize: 'Standardstørrelse på tekst',
  clearData: 'Slet historik og favoritter',
  clearDataConfirm: 'Slette al historik, favoritter og gemte positioner?',
  dataCleared: 'Data slettet.',
  privacy: 'Alt gemmes kun på denne enhed. Ingen sporing, ingen konto, ingen overførsel.',
  sizeLabels: ['Lille', 'Normal', 'Stor', 'Ekstra stor'],
  timeUnknown: '–',
});

export function stateText(state) {
  return STATES[state] || STATES.error;
}

export function errorText(code) {
  return ERRORS[code] || ERRORS.unsupportedFormat;
}

export function formatClock(seconds) {
  if (!Number.isFinite(seconds) || seconds < 0) return '00:00';
  const total = Math.floor(seconds);
  const hours = Math.floor(total / 3600);
  const minutes = Math.floor((total % 3600) / 60);
  const secs = total % 60;
  return hours > 0
    ? `${hours}:${String(minutes).padStart(2, '0')}:${String(secs).padStart(2, '0')}`
    : `${String(minutes).padStart(2, '0')}:${String(secs).padStart(2, '0')}`;
}
