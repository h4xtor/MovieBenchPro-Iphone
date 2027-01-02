# Testplan og statusmærker

Denne fil siger præcis, hvad der kan bevises hvor, og hvad de fire mærker betyder. Den findes for at forhindre, at noget bliver kaldt PASS, som ikke er prøvet.

## Mærkerne

| Mærke | Betyder |
|---|---|
| **PASS** | Kørt automatisk eller prøvet på rigtigt udstyr, med et resultat der kan ses |
| **FAIL** | Kørt, og det virkede ikke. Der skal stå hvad der skete |
| **BLOCKED** | Kunne ikke køres, fordi noget andet mangler. Der skal stå hvad |
| **NOT TESTED** | Ikke prøvet. Det er en ærlig status, ikke en fejl |

**Ingen funktion må stå som PASS på grundlag af, at koden ser rigtig ud.** Enten er den kørt, eller den er NOT TESTED.

## Hvor kan hvad bevises

| Funktion | Simulator (CI) | Playwright WebKit (CI) | Kun rigtigt udstyr |
|---|---|---|---|
| Appen starter | Ja | — | — |
| Bibliotek, historik, favoritter | Ja | Ja | — |
| Afspil MP4 | Ja | Ja | — |
| Afspil MOV | Ja | Ja | — |
| Afspil HLS | Ja, hvis teststream findes | Ja, hvis teststream findes | — |
| Play, pause, ±30 s, tidslinje | Ja | Ja | — |
| Fuldskærm | Ja | Ja | — |
| Fortsæt hvor du slap | Ja | Ja | — |
| SRT/VTT med æ, ø, å | Ja (unit) | Ja | — |
| UTF-16 og Windows-1252 | Ja (unit) | Ja | — |
| Tekstforskydning og størrelse | Ja | Ja | — |
| Dansk fejlbesked ved dårligt format | Ja | Ja | — |
| Stående og liggende | Ja | Ja | — |
| iPhone og iPad | Ja | Ja | — |
| **Chromecast** | **Nej** | **Nej** | **Ja — TV på samme netværk** |
| **Undertekster på TV** | **Nej** | **Nej** | **Ja** |
| **AirPlay** | **Nej** | **Nej** | **Ja — Apple TV eller AirPlay-skærm** |
| **Billede-i-billede** | Delvist (API findes, virker ikke i sim) | **Nej** | **Ja** |
| **Batteriforbrug** | **Nej** | **Nej** | **Ja** |
| **Installation af IPA** | **Nej** | **Nej** | **Ja — Sideloadly på Windows** |
| Dansk tekst inde i filmen (iPhone 17-udgaven) | Ja | — | — |
| Tale til tekst (iPhone 17-udgaven) | Nej, men samme kode kører på en Mac i CI | — | — |
| **Oversættelse til dansk på telefonen** | **Nej** | **Nej** | **Ja — iPhone 17 med iOS 27** |
| **Dansk tekst på TV over AirPlay** | **Nej** | **Nej** | **Ja — Apple TV eller AirPlay-modtager** |
| **iOS 15 på rigtig iPad mini 4** | **Nej** — Xcode leverer ikke iOS 15-runtime | **Nej** | **Ja** |
| **Rigtig Safari på iPhone/iPad** | **Nej** | **Nej** — WebKit på Linux er ikke Safari | **Ja** |

De rækker, der står med fed, må **aldrig** stå som PASS i en rapport, medmindre nogen har prøvet dem på det rigtige udstyr og skrevet hvad de så.

## Sådan kører CI

| Workflow | Hvor | Hvad | Tidsgrænse |
|---|---|---|---|
| `secret-scan.yml` | Ubuntu | Gitleaks + scan for private IP-adresser og Windows-stier | 10 min |
| `ios.yml` → `fixtures` | Ubuntu | Genererer testklip med ffmpeg | 10 min |
| `ios.yml` → `build-and-test` | macOS 15 | Bygger iOS 15- og iOS 16-udgaven, kører unit- og klik-test på iPhone og iPad, tager skærmbilleder, pakker to IPA'er | 30 min |
| `iphone17.yml` | macOS 27 + Ubuntu | Bygger iPhone 17-udgaven, kører unit- og klik-test på iPhone 17-simulator, læser tekstsporet med ffmpeg og kører talegenkendelsen på en Mac | 30 min |
| `pwa.yml` → `fixtures` | Ubuntu | Samme testklip | 10 min |
| `pwa.yml` → `test` | Ubuntu | Playwright WebKit, skærmbilleder | 20 min |

Mac-jobbet kører **kun**, når der er ændret noget i `MovieBenchPro/`, testmapperne, `fixtures/` eller selve workflow-filen. En ny push på samme branch stopper den forrige kørsel. Det er med vilje: Mac-minutter er den dyreste ressource, vi har.

## Hvad brugeren selv skal prøve

Det kan vi ikke gøre for ham, og det skal stå sidst i rapporten som en liste, ikke som en fodnote:

1. Installere `MovieBenchPro-ios15-unsigned.ipa` på iPad mini 4 med Sideloadly
2. Åbne en rigtig videofil og se, at den spiller
3. Importere en SRT-fil med æ, ø og å og se, at teksten står rigtigt
4. Prøve AirPlay mod sin Apple TV eller AirPlay-skærm
5. Prøve billede-i-billede
6. Caste til TV'et fra begge udgaver (`ios15` med SDK 4.8.4 og `ios16` med SDK 4.8.6), og se at der står "Dansk aktiv" og at lyden kun kommer fra TV'et
7. Se hvor meget strøm en lang film tager
8. Åbne hjemmeside-appen i Safari og lægge den på hjemmeskærmen
9. Installere `MovieBenchPro-iphone17-unsigned.ipa` på iPhone 17, lave danske undertekster til en film og se den med tekst på TV'et over AirPlay

## Definition på færdig

- PWA'en kan åbnes og lægges på hjemmeskærmen
- Begge native targets bygger, og testene består i simulatoren på iPhone og iPad
- To IPA'er er bygget, og vejledningen er skrevet
- Alle knapper virker — ingen pladsholdere
- Ingen kritiske eller alvorlige fund fra revieweren er åbne
- Alt, der kræver rigtigt udstyr, står som NOT TESTED og ikke som PASS
