# MovieBenchPro — PWA

Ren statisk hjemmeside-app til iPhone og iPad. Ingen framework, ingen build-step, ingen backend,
ingen sporing. Alle filer kan serveres direkte fra en mappe.

## Kør lokalt

```bash
npm install
node scripts/server.js
```

Åbn `http://localhost:4173/pwa/`. Serveren er kun til udvikling og tests; appen virker på en
hvilken som helst statisk host bagefter.

## Test

```bash
npm test
```

Kun WebKit. `playwright.config.js` starter selv serveren. Testene peger på klippene i
`../fixtures/`. Hvis de endnu ikke er genereret, kan du pege på en lokal mappe med
`MBP_FIXTURES_DIR` — kun til lokal kørsel.

## Filer

| Fil | Ansvar |
|---|---|
| `index.html` | Skallen: bibliotek, afspiller, indstillinger |
| `css/app.css` | Mørkt design, stående og liggende, safe-area |
| `js/strings.js` | Alle danske tekster, tilstande og fejltabel |
| `js/store.js` | IndexedDB: historik, favoritter, position, indstillinger |
| `js/subtitles.js` | Afkodning (BOM → charset → nul-heuristik → UTF-8 → Windows-1252), SRT/VTT, forskydning |
| `js/player.js` | Tilstandsmaskine, genforsøg, fejlhåndtering, tidslinje |
| `js/app.js` | Limer brugerflade og moduler sammen, AirPlay, service worker |
| `sw.js` | Offline-skal. Video og links bliver aldrig cachet |
| `manifest.webmanifest` | Installation på hjemmeskærmen, `display: standalone` |
| `icons/` | Fire PNG'er genereret af `scripts/make-icons.js`, ingen eksternt materiale |

`scripts/make-icons.js` og `scripts/server.js` er udviklingsværktøjer. Appen selv kører ikke
nogen af dem.

## Privatliv

Alt gemmes i IndexedDB på enheden. Ingen cookies, ingen analytics, ingen CDN, ingen eksterne
kald ud over det videolink brugeren selv indsætter. Der findes ingen Chromecast-knap, ingen
udskudte funktioner og ingen søgning efter film.

## AirPlay

Knappen vises kun, når `video.webkitShowPlaybackTargetPicker` findes. På enheder uden AirPlay
findes knappen slet ikke.

## Teststatus

De automatede tests kører i WebKit på Linux — ikke i Safari på iPhone eller iPad. Følgende
kræver en rigtig enhed og er **NOT TESTED** her:

- Installation på hjemmeskærmen og `apple-touch-icon`
- AirPlay-knappen og valg af TV
- Nativ HLS-afspilning af `.m3u8` (Safari kan det, WebKit på Linux kan det ikke)
- Fuldskærm via `webkitEnterFullscreen`
- Safe-area på en fysisk enhed med hak

WebKits HTML5-video understøttelse på Linux er ikke identisk med iOS Safaris. Et gennemført
testløb siger kun noget om den testede WebKit-bygning.

## Udgivelse

Brugeren har sagt nej til offentlig udgivelse. Intet deployes, intet slås op, intet sendes ud.
CI gemmer skærmbilleder som artifact — det er nok.
