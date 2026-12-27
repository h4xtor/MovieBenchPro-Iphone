# MovieBenchPro-Iphone

En videoafspiller til iPhone og iPad — til dine egne videofiler og til links, du selv indsætter.

Dansk brugerflade, mørkt design, stående og liggende.

## Hvad den kan

- Afspille MP4, MOV og HLS
- Spille af, pause, spole, ±30 sekunder, fuldskærm
- Fortsætte hvor du slap, med historik og favoritter — gemt kun på enheden
- Importere SRT og VTT med korrekt æ, ø og å, også UTF-16 og Windows-1252
- Skubbe teksten frem og tilbage, ændre størrelse, slå til og fra
- Chromecast med dansk tekst på TV'et, telefonen som fjernbetjening
- AirPlay og billede-i-billede
- Søge danske undertekster hos OpenSubtitles med din egen nøgle, gemt i Keychain

## De tre udgaver

| Fil | Kræver | Chromecast |
|---|---|---|
| `MovieBenchPro-ios16.ipa` | iOS 16 eller nyere | Ja (Google Cast SDK 4.8.6) |
| `MovieBenchPro-ios15.ipa` | iOS 15 eller nyere | Ja (Google Cast SDK 4.8.4) |
| `MovieBenchPro-iphone17.ipa` | iOS 27 på iPhone | Ja (Google Cast SDK 4.8.6) |

Google Cast SDK 4.8.6 kræver iOS 16, så iOS 15-udgaven bruger den ældre, officielle SDK 4.8.4, der understøtter iOS 15. Ellers er de to første udgaver identiske.

**iPhone 17-udgaven** laver selv danske undertekster ud fra filmens lyd. Det sker på telefonen, og lyden forlader den ikke. Den kan også lægge teksten ind i filmen, så TV'et viser den over AirPlay. Udgaven virker med MP4- og MOV-filer og direkte links til filer. Kataloget og webafspilleren er ikke med.

## Udvikling

Se [docs/ARKITEKTUR.md](docs/ARKITEKTUR.md) for de fælles aftaler, tilstande, fejlkoder og design-tokens.

Se [docs/INSTALLATION.md](docs/INSTALLATION.md) for hvordan du installerer IPA'en på din iPad.

## Licens

MIT — se [LICENSE](LICENSE).
