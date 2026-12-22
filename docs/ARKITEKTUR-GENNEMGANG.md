# Arkitekturgennemgang — MovieBenchPro-Iphone

Uafhængigt sidste lag før Reviewer og merge til `main`. Gennemgangen er lavet på `integration` ved `f9e19e0` (`ContainerGate` og `CodecGate porteret fra Android med unit-tests`) og sammenholdt med `docs/ARKITEKTUR.md`, `docs/TESTPLAN.md`, `README.md`, `docs/INSTALLATION.md`, `MovieBenchPro/project.yml`, `.github/workflows/ios.yml`, PWA'en og kildekoden i `MovieBenchPro/`.

Statusmærker følger `docs/TESTPLAN.md`: **PASS** er kun kørte beviser; statisk kodelæsning giver **NOT TESTED** for adfærd, ikke PASS. Denne gennemgang har ikke kørt Xcode, simulator eller Playwright — alle fund nedenfor er statiske, medmindre andet er angivet.

Dokumentet er skrevet som **pre-merge-gate**: det vurderer `integration`, mens `main` endnu ikke har alle integrationens commits (bl.a. `docs/ARKITEKTUR.md` §4b/4c, §10b, §11 og de porterede `Sub/`-moduler). Fundene gælder derfor det, der skal merges til `main`, ikke nødvendigvis `main` i sig selv.

## 1. Kontrakt-tjek mod `docs/ARKITEKTUR.md`

| Afsnit | Status | Konkret fund |
|---|---|---|
| §1 To targets / én kildekode | **Delvist** | `MovieBenchPro/project.yml:17-61` bygger begge targets fra samme `MovieBenchPro/`, `Cast/`, `Sub/`. Forskellen er nu ikke længere Cast eller ej: iOS 16 linker SPM `GoogleCastDynamic` 4.8.6 (`project.yml:11-14,27-29`), iOS 15 linker manuel `Vendor/GoogleCastSDK/GoogleCast.xcframework` 4.8.4 (`project.yml:47-55`). Kontrakten i `docs/ARKITEKTUR.md:11-16` og `README.md:20-25` siger stadig iOS 15 = «Nej» til Chromecast, mens `docs/INSTALLATION.md:9-14` siger «Ja». |
| §2 Tilstandsmaskine (9 tilstande, danske tekster) | **Afviger** | `PlayerController.swift:6-39`, `CastView.swift:108-129` og `pwa/js/strings.js:3-13` har alle 9 tilstande med korrekte danske tekster. Men `PlayerController.swift:321-336` sætter `state = .reconnecting` og kalder umiddelbart derefter `loadInternal(...)`, som ved `PlayerController.swift:220` sætter `state = .loading`. Tilstanden `reconnecting` («Genforbinder…») er derfor ikke observerbar i den native afspiller. PWA'en gør det rigtigt i `pwa/js/player.js:190-209`. |
| §2 Højst 3 genforsøg, ingen auto-restart, ingen dobbelt lyd | **Stemmer** | `PlayerController.swift:90,321` (3 forsøg, 4. fejl → `fail`), `CastController.swift:43,518-545` (3 forsøg), `CastController.swift:585-593` (autoplay kun ved `wasPlayingBeforeDisconnect`), `PlayerController.swift:630-644` (pauser `player` ved cast). |
| §3 Stigende load-session ID | **Stemmer i kerneflow** | `PlayerController.swift:76,174-175,407-409,448-449`, `CastController.swift:81,223-224,468,695-708`, `pwa/js/player.js:22,83-84,260`, `pwa/js/app.js:82,185-187`, `PlayerView.swift:570,707-708`. Undtagelse: `WebPlayerModel.applyMessage` (`WebPlayerModel.swift:156-194`) har intet sessions-ID; sene JS-beskeder fra en tidligere side kan overskrive `capturedStream`. |
| §4 Cue-model og afkodningsrækkefølge | **Stemmer** | `SubtitleModels.swift:5-15,29-77`, `SubtitleParser.swift:9-67`, `SubtitleTextDecoder.swift:17-54` følger præcis BOM → declared charset → nul-byte-heuristik (første 256 bytes) → strict UTF-8 → Windows-1252. `decode` er `internal`, ikke `public` som kontrakten angiver (`SubtitleTextDecoder.swift:9`, `SubtitleParser.swift:31` er `public` og viderestiller) — det påvirker kun direkte testadgang udefra. |
| §4b Swift-API (`Sub/`) | **Stemmer** | `SubtitleCue`, `SubtitleParseError`, `SubtitleParser.parse/decode/toWebVTT/shift`, `SubtitleTimeline` matcher signaturerne i `docs/ARKITEKTUR.md:96-129` ordret (`SubtitleModels.swift:5-42`, `SubtitleParser.swift:9-67`). |
| §4c Swift-API (`Cast/`) | **Kontrakten er forældet** | `CastBridge.swift:13-42` matcher `CastDevice`, `CastState`, `CastingControlling` ordret. `CastBridge.swift:54-68` tilføjer `CastingStreamControlling` og `makeStreamCapable()`, og `CastAvailability.isSupported` er nu `true` i begge targets, fordi 4.8.4 er linket ind i iOS 15. `docs/ARKITEKTUR.md:167-176` og `§10b` (`cast.knap` «findes ikke i iOS 15-udgaven») modsiges af implementeringen. Det er et bevidst produktvalg efter `IOS15-CAST.md`, men kontrakten er ikke opdateret. |
| §5 Fejltabel (12 koder) | **Stemmer** | `AppError.swift:6-47` og `pwa/js/strings.js:15-28` har identiske koder og danske tekster. `CastController.swift:181,266,277,544` bruger hardcodede men identiske tekster. `castLost` og `castNoSubtitle` er defineret, men udsendes aldrig fra nogen kodevej. |
| §6 Lagring / nøgle i Keychain | **Stemmer** | `LibraryStore.swift` (Codable JSON i Application Support), `SettingsView.swift:39-50` + `KeychainHelper.swift`, `pwa/js/store.js` (IndexedDB). Ingen nøgler i kode eller logs; `StreamFilter.safe` (`StreamFilter.swift:147-152`) og `CastController.safeURLString` (`CastController.swift:331-338`) stripper query/fragment. |
| §7 Design-tokens | **Stemmer** | `Design.swift:4-23` og `pwa/css/app.css:2-9` har samme 8 hex-værdier (`#08090F`, `#11152A`, `#1A2035`, `#7B5CFF`, `#9151CC`, `#FFFFFF`, `#BCC2DE`, `#FF9AAF`). |
| §8 Spejling af `.apk` | **Delvist** | Se afsnit 2. |
| §9 Cast-regler | **Delvist** | `hasStartedOnTV` sættes først efter to positive position-moving statusser (`CastController.swift:547-572`), men **forbruges aldrig** af UI eller `PlayerController`: `CastController.swift:754-767` sætter `state = .playing` direkte fra `status.playerState`, så «Afspiller» kan vises før TV-uret har flyttet sig. `isSubtitleActive` følger reglen korrekt (`CastController.swift:719-721`, `CastView.swift:44-48`). `seekConfirmToleranceMs = 3_000` matcher (`CastController.swift:45,738-747`). `GCKErrorCodeCancelled`-undtagelsen fra `IOS15-CAST.md:99-102` er **ikke** implementeret i `attemptReconnection()` (`CastController.swift:518-536`). |
| §10b Accessibility-identifikatorer | **Stemmer** | Alle navne fra `docs/ARKITEKTUR.md:266-329` findes med korrekt stavning i `BibliotekView.swift`, `PlayerView.swift`, `CastView.swift`, `SettingsView.swift`, `ImportView.swift` og `UITestSupport`. Tillægs-ID'er til katalog/webspiller/import (`katalog.*`, `webspiller.*`, `import.*`, `soeg.*`) er dokumenteret i koden, ikke i §10b. |
| §11 Ejerskab | **Stemmer** | Filerne ligger i de aftalte mapper; `main..integration` er ét samlet integrationstrin uden krydsredigeringer i denne gennemgang. |

## 2. Spejling af `h4xtor/MovieBenchPro` (`.apk`)

**Katalog og spejle — 1:1 internt, ikke verificeret mod Android-kilden.** `MovieBenchPro/MovieBenchPro/Catalog.swift:44-98` og `pwa/js/catalog.js:12-71` har begge præcis **4 sektioner og 28 sider** med identiske navne, primær-URL'er, noter og spejllister (maskinel sammenligning: ingen afvigelser i felterne). `CatalogView.swift:20-217` har live søgefilter, «Senest brugte», responsivt gitter (2/3/4/5 kolonner ved 600/900/1200 pt) og spejlvalg ved tryk/langt tryk; `pwa/js/app.js:335-425` har samme funktioner med panel i stedet for ActionSheet. **Eneste tekstafvigelse:** første sektionsoverskrift er `4K · AUTO-NEXT · DAILY DRIVERS` i `Catalog.swift:55`, men `4K · AUTO-NEXT · DAGLIGE DRIVERE` i `pwa/js/catalog.js:14`. Android's `Catalog.java` ligger ikke i dette repo, så 1:1-mod `.apk` kan ikke bevises her — kun 1:1 mellem iOS og PWA.

**`WebPlayerView`/FrameAgent — funktionsmæssigt tæt, men med compile-blocker.** `WebPlayerModel.swift:245-335` porter `FrameAgent.java`: `WKUserScript` ved `atDocumentStart`, `forMainFrameOnly: false`, hooks på `fetch` og `XMLHttpRequest`, `PerformanceObserver` + 1,5 s resource-sweep, `<video>`-status (`t/p/r/d`) hvert 250 ms, `__mbAgentStop`, popup-blokering (`WebPlayerModel.swift:220-228`) og annonceblokering (`WebPlayerModel.swift:235-241`). `PWA-begrænsningen` i `docs/ARKITEKTUR.md:235` respekteres: PWA'en åbner sider direkte. `WebPlayerView.swift:92` kalder dog en ikke-eksisterende signatur (se P0 nedenfor), så hele `MovieBenchPro`-targetet kompilerer ikke som det står.

**`StreamFilter` — fuld port.** `MovieBenchPro/Sub/StreamFilter.swift:9-153` har alle ni aftalte metoder (`typed`, `isTyped`, `isTypedPlaylist`, `isStream`, `isOldFile`, `isInitSegment`, `siblingPlaylists`, `isCaptured`, `isAd`, `safe`), 95 annonceværter og samme 200-entry-grænse som Java. `StreamFilterTests.swift` (346 linjer) dækker porten.

**`TitleParser` — fuld port og korrekt koblet.** `MovieBenchPro/Sub/TitleParser.swift:6-191` har `ParsedTitle` (titel, år, sæson, episode, IMDb), `label`, `cleanTitle`, `notSite`; `WebPlayerModel.swift:103-124` bruger den til dansk undertekstsøgning via `OpenSubtitlesClient`, og `TitleParserTests.swift` (294 linjer) dækker den.

**`ContainerGate` og `CodecGate` — porteret og testet, men ikke koblet til afspilning/omkodning.** `ContainerGate.swift:41-59` + `ContainerGate+Header.swift:10` + `ContainerGate+Bytes.swift` giver både extension- og byte-sniffing med `Verdict` (`playable`/`needsRemux`/`needsTranscode`/`unsupported`), og `CodecGate.swift:6-124` klassificerer H.264/HEVC/AAC/MP3/FLAC/Opus vs. VP9/AV1/DTS/Dolby. Men:
- `ContainerGate.verdict(for:)` (`ContainerGate.swift:41-43`) kalder **kun** `verdict(forPathExtension:)`; `verdict(forHeader:)` har ingen produktionskaller og er kun unit-testet.
- `CodecGate` har **ingen produktionskaller overhovedet** (kun `CodecGateTests.swift` og kommentarer i `ContainerGate+*.swift`).
- Der findes ingen remux- eller transcode-motor i appen. `WebPlayerModel.canPlayDirectly` (`WebPlayerModel.swift:92-98`) bruger `ContainerGate` som *afvisningsfilter*: `.mkv` og `.webm` bliver afvist med «Formatet kan ikke afspilles direkte…», selv om `CastController.mediaContentType(for:)` (`CastController.swift:312-326`) og `LocalMediaServer.mediaContentType(forPathExtension:)` (`LocalMediaServer.swift:87-97`) eksplicit understøtter dem. `ImportView.swift:98-105,121-124` tillader kun MP4/MOV/M3U8 og afviser MKV/AVI ved import.

**Kritisk mangler i forhold til `.apk`:** (1) ingen omkodning/remux af MKV/AVI/DTS, selv om `docs/ARKITEKTUR.md:233` tillader det «når kerneflowet er stabilt»; (2) ingen tale-genkendelse/automatisk oversættelse (samme undtagelse); (3) `ContainerGate`/`CodecGate` er klassifikatorer uden handling. Kerneflowet er dermed stabilt nok til at disse er de næste store huller, men de er ikke en regression i forhold til de tidligere aftalte krav.

## 3. Integrationsrisici

### P0 — Kompileringsblokker og funktionelle brud

1. **Signatur-mismatch i webafspilleren (kompilerer ikke).** `WebPlayerView.swift:92` kalder `castStream(stream: stream)`, mens `WebPlayerModel.swift:58` definerer `func castStream(_ stream: CapturedStream, title: String)`. Ingen overload med default-argument findes. Begge targets fejler ved `xcodebuild`.
2. **Mojibake i tre danske brugerstrenger.** `WebPlayerView.swift:73` (`"Fundet strÃ¸m: …"`), `WebPlayerView.swift:124` (`"SÃ¸ger danske underteksterâ€¦"`) og `WebPlayerModel.swift:110` (`"Kunne ikke finde en titel at sÃ¸ge efter."`). UTF-8 er blevet læst som Windows-1252 og gemt igen. Gennemgang med `Ã|â€` fandt præcis disse tre steder i hele repoet.
3. **`Cast`-knap i webafspilleren sender til intet TV.** `WebPlayerView.swift:90-102` kalder `castStream`, som i `WebPlayerModel.swift:58-85` laver en *ny* `CastAvailability.make()` og kalder `session.loadStream(...)` uden at vælge eller forbinde til en `CastDevice`. `CastController.queueLoadIfPossible` (`CastController.swift:343-351`) returnerer tidligt, når `activeMediaClient == nil`, og `controlMessage` sættes alligevel til «Sender til TV…». Samtidig opretter `WebPlayerView.init` (`WebPlayerView.swift:34-40`) en separat `CastSessionModel`, så der findes to uafhængige `CastController`-instanser i samme skærm.
4. **Cast-tidslinjen bruger et lokalt ur i stedet for TV'ets tid.** `PlayerController.tick()` (`PlayerController.swift:482-493`) lægger `+250` ms til `currentTimeMs`, når `isCastingActive`, og ignorerer `CastController.currentPositionMs` (`CastController.swift:36,413,432,745,749`). Dermed når hverken 3-sekunders-bekræftelse eller tilbagefald til TV'ets faktiske tid (`docs/ARKITEKTUR.md:246`) frem til `spiller.tidslinje`.
5. **`hasStartedOnTV` er død kode i UI'et.** `CastController.swift:563-564` beregner flaget korrekt, `CastSessionModel.swift:43-46` republiserer det, men ingen læser det. `CastController.swift:754-767` viser `.playing` uden at kræve, at TV-uret har flyttet sig, i modstrid med `docs/ARKITEKTUR.md:244`.

### Dubletter og døde koblinger

- `PlayerController.castStream(url:title:cues:shiftMs:contentTypeOverride:)` (`PlayerController.swift:647-667`) har **ingen kaller**. `WebPlayerModel.castStream` (`WebPlayerModel.swift:58-85`) går direkte til `CastSessionModel.loadStream`, så `PlayerController.castSessionActive` og `state = .connecting` sættes aldrig ved cast fra webafspilleren. To konkurrerende cast-indgange.
- `CastAvailability.makeStreamCapable()` (`CastBridge.swift:63`) defineres, men bruges ikke; `CastSessionModel.loadStream` (`CastSessionModel.swift:76`) laver i stedet `controller as? CastController`.
- `WebPlayerModel.swift:3-5` importerer `GoogleCast` under `#if canImport(GoogleCast)`, men bruger ikke modulet i filen.
- `CastBridge.swift:3-7,25-26,48`, `CastView.swift:3-4`, `CastSessionModel.swift:71-73`, `CastUITests.swift:3`, `ios.yml:121,185`, `README.md:20-25`, `docs/ARKITEKTUR.md:11-16,167-176,314` og `docs/INSTALLATION.md:101` beskriver stadig «iOS 15 uden Cast». Det er inkonsistent med `project.yml:47-55` og `docs/INSTALLATION.md:9-14`. Reviewer vil med rette slå dette op som kontraktbrud, hvis det ikke opdateres før merge.
- `docs/ARKITEKTUR.md:51` (løs bullet i §2 uden underafsnit) og `docs/ARKITEKTUR.md:239` har dobbelt mellemrum; redaktionelt, ikke funktionelt.

### PWA `app.js` ↔ `catalog.js` og `index.html`

**Ingen mismatch fundet.** Alle 45 `$('…')`-ID'er i `pwa/js/app.js` findes i `pwa/index.html`; `app.js` bruger præcis `catalog.filterSites`, `catalog.allSites` og `catalog.allUrls` fra `pwa/js/catalog.js:74-92`, og `pwa/js/strings.js:15-28` matcher `AppError.swift:20-47` fejl for fejl. `pwa/js/player.js` har samme maksimale 3 genforsøg og sessions-ID.

### Byg- og CI-risici med Cast 4.8.4 på iOS 15

- `MovieBenchPro/project.yml:47-55` afhænger af `Vendor/GoogleCastSDK/GoogleCast.xcframework`, som **ikke** er i repoet (`.gitignore:23`) og hentes af `.github/workflows/ios.yml:87-97` via `curl` fra `dl.google.com` uden checksum eller versionslås på filindhold. Hvis Googles download-URL eller zip-struktur ændres, fejler både legacy-simulatorbygget og iOS 15-IPA'en.
- 4.8.4 og 4.8.6 har ifølge `IOS15-CAST.md:93-95` samme kerne-API, men API-forskydninger er **ikke kompileret** endnu; `IOS15-CAST.md:127-129` slutter eksplicit med `NOT TESTED`.
- `IOS15-CAST.md:99-102` advarer om `GCKErrorCodeCancelled` (især ved afvisning af Cast-vilkår): appen må ikke auto-retry i det tilfælde. `CastController.swift:674-678` og `:659-672` kalder `attemptReconnection()` for enhver fejl uden denne undtagelse.
- `Info.plist:42-48` har korrekt `NSLocalNetworkUsageDescription` og `_googlecast._tcp` / `_CC1AD845._googlecast._tcp`, men har ikke `NSAllowsLocalNetworking`; om TV'et overhovedet kan hente den lokale HTTP-server i `LocalMediaServer.swift` på en iOS 15-enhed er **NOT TESTED** på rigtigt udstyr.

### CI-risici (Mac-tidsgrænse 30 min)

`.github/workflows/ios.yml:62` sætter `timeout-minutes: 30` på `macos-15`, og jobbet udfører sekventielt: `brew install xcodegen` (`:79-82`), curl+unzip af 4.8.4 (`:87-97`), `xcodegen generate` (`:99-101`), SPM-opløsning af GoogleCast 4.8.6 ved første byg, legacy simulator build (`:122-134`), unit-test iPhone (`:136-149`), UI-test iPhone (`:151-166`), UI-test iPad (`:168-183`), legacy-app start på iPad (`:187-208`) og to Release-IPA-byg (`:227-267`). Der er **ingen caching** af homebrew, SPM packages eller DerivedData, og hvert `xcodebuild`-kald bruger sin egen `-derivedDataPath`, så intet genbruges mellem trin. Med to Cast-frameworks i samme job er 30 minutter reelt trangt; en enkelt langsom SPM-hentning eller simulator-boot kan udløse timeout. `concurrency.cancel-in-progress` (`:22-24`) afbryder gamle kørsler, hvilket begrænser spild.

## 4. Konkrete anbefalinger, prioriteret

**P0 — før merge til `main`:**

1. `MovieBenchPro/MovieBenchPro/WebPlayerView.swift:92` — ret kaldet til `castStream(stream, title: model.pageTitle.isEmpty ? request.siteName : model.pageTitle)` (eller giv `title` en default i `WebPlayerModel.swift:58`), og kobl knappen til en eksisterende `CastSessionModel` med device-valg i stedet for en ny `CastAvailability.make()` i `WebPlayerModel.swift:65-67`. Fjern den ubrugte `CastSessionModel` i `WebPlayerView.init:34-40` eller del den med modellen.
2. `MovieBenchPro/MovieBenchPro/WebPlayerView.swift:73,124` og `WebPlayerModel.swift:110` — erstat de tre mojibake-strenge med korrekt UTF-8: `Fundet strøm:`, `Søger danske undertekster…`, `Kunne ikke finde en titel at søge efter.`
3. `MovieBenchPro/MovieBenchPro/PlayerController.swift:482-493` — erstat den lokale `+250`-ur-tælling med `castModel.currentPositionMs` (tilføjfelt til `CastSessionModel:9-47`), så `spiller.tidslinje` følger TV'ets faktiske tid og 3 s / 5 s seek-bekræftelse fra `CastController.swift:738-750` når brugerfladen.
4. `MovieBenchPro/Cast/CastController.swift:754-767` / `CastView.swift:39-48` — lad `state = .playing` og en evt. succesindikator afhænge af `hasStartedOnTV`, jf. `docs/ARKITEKTUR.md:244`. Tilføj Xcode UI-test af `cast.dansk` kun efter bekræftet spor (findes allerede i `CastUITests.swift:43-50` som negativ test).
5. `MovieBenchPro/Cast/CastController.swift:659-678` — håndter `GCKErrorCodeCancelled` uden reconnect, jf. `IOS15-CAST.md:99-102`, før 4.8.4 tages i brug på iOS 15.

**P1 — før Release / Reviewer:**

6. `docs/ARKITEKTUR.md:11-16,167-176,314`, `README.md:20-25`, `docs/INSTALLATION.md:101`, `CastBridge.swift:3-7,25-26,48`, `CastView.swift:3-4`, `CastSessionModel.swift:71-73`, `CastUITests.swift:3`, `.github/workflows/ios.yml:121,185` — opdater kontrakt og kommentarer til «Cast i begge udgaver: 4.8.6 (iOS 16) / 4.8.4 (iOS 15)». Fjern eller omformuler kravet om at `cast.knap` ikke findes i iOS 15.
7. `MovieBenchPro/MovieBenchPro/PlayerController.swift:321-336` — behold `.reconnecting` i et synligt tidsrum (eller flyt `state = .reconnecting` til efter `loadInternal`), så tilstandsmaskinen i §2 og «Genforbinder…» faktisk kan ses.
8. `MovieBenchPro/MovieBenchPro/WebPlayerModel.swift:92-98` og `AppError.swift:61-69` — saml ét fælles format-tjek for captured streams, så «Afspil i app» / «Cast» ikke tilbydes for `.mkv`/`.webm`/ukendte typer som `PlayerController` eller `CastController` derefter afviser. Brug `ContainerGate.verdict(forHeader:)` ved lokale filer med løgnagtig ending.
9. `.github/workflows/ios.yml:62,87-97` — pin SHA-256 på 4.8.4-zip'en og overvej `actions/cache` for SPM + DerivedData, eller hæv timeout til 45 min, før Mac-jobbet bliver flaskehals.

**P2 — næste omfang (efter stabilt kerneflow, jf. `docs/ARKITEKTUR.md:233`):**

10. Kobel `CodecGate` til en konkret omkodnings-/remux-sti (MKV/AVI/DTS → MP4/AAC) og `ImportView.swift:98-105` til de understøttede output; indtil da er `CodecGate` kun en klassifikator med tests, ikke en funktion i appen.
11. Fjern dubletten `PlayerController.castStream` (`PlayerController.swift:647-667`) eller brug den som eneste cast-indgang fra `WebPlayerView`, så `castSessionActive` og `state` holdes ét sted.
12. Tilføj sessions-ID til `WebPlayerModel.applyMessage` (`WebPlayerModel.swift:156-194`), så sene JS-beskeder fra en tidligere navigation ikke overskriver `capturedStream`.
13. Ryd op i ubrugte `import GoogleCast` (`WebPlayerModel.swift:3-5`) og `CastAvailability.makeStreamCapable()` (`CastBridge.swift:63`).

## 5. Hvad der kan bevises i CI — og hvad der står NOT TESTED

**Kan bevises i CI (når P0 er rettet):**
- At begge targets kompilerer med henholdsvis 4.8.6 og 4.8.4 (`.github/workflows/ios.yml:122-134,227-267`).
- At `SubtitleParser`, `SubtitleTextDecoder`, `SubtitleTimeline`, `StreamFilter`, `TitleParser`, `ContainerGate`, `CodecGate` og `LocalMediaServer.resolveRange` består unit-tests i `MovieBenchProTests/` på iPhone-simulator.
- At §10b-identifikatorerne findes, og at bibliotek, afspilning, undertekst, fejlbeskeder og indstillinger reagerer i klik-test på iPhone og iPad (`MovieBenchProUITests/`), samt at PWA'en består Playwright WebKit (`pwa/tests/pwa.spec.js`).
- At kataloget har 4 sektioner / 28 sider og ingen query-tokens i viste URLs (`StreamFilter.safe`).

**NOT TESTED — kræver rigtigt udstyr (jf. `docs/TESTPLAN.md:34-43`):**
- Chromecast-opdagelse, tilslutning, lyd kun fra TV, «Dansk aktiv» bekræftet af TV, `hasStartedOnTV`, ±30 s og seek-bekræftelse inden for 3 s — på TV + iPad mini 4 (iOS 15.3.1, 4.8.4) og iOS 16-enhed (4.8.6).
- Om `LocalMediaServer` kan nås af TV'et over LAN på iOS 15 uden `NSAllowsLocalNetworking`.
- AirPlay, billede-i-billede, batteriforbrug, sideloading med Sideloadly og rigtig Safari på iPhone/iPad.
- 1:1-sammenligning af katalog, `FrameAgent`, `StreamFilter`, `TitleParser`, `ContainerGate` og `CodecGate` mod Android's `Catalog.java` m.fl., da Android-kilden ikke ligger i dette repo.
