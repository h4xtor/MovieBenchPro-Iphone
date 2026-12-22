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

## Hvad den ikke kan

- Ingen liste over streamingsider eller spejladresser
- Ingen indbygget browser, der finder videolinks
- Ingen omgåelse af DRM, login eller adgangskontrol
- Ingen genbrug af cookies eller skjulte headers

## De to udgaver

| Fil | Kræver | Chromecast |
|---|---|---|
| `MovieBenchPro-ios16.ipa` | iOS 16 eller nyere | Ja |
| `MovieBenchPro-ios15.ipa` | iOS 15 eller nyere | Nej |

Chromecast-biblioteket fra Google kræver iOS 16, og derfor findes der en udgave uden til ældre enheder. Alt andet er identisk.

## Udvikling

Se [docs/ARKITEKTUR.md](docs/ARKITEKTUR.md) for de fælles aftaler, tilstande, fejlkoder og design-tokens.

Se [docs/INSTALLATION.md](docs/INSTALLATION.md) for hvordan du installerer IPA'en på din iPad.

## Licens

MIT — se [LICENSE](LICENSE).
