# Testfiler (fixtures)

Alt i denne mappe er genereret af `generer.sh` ud fra en sort baggrund, en
genereret 880 Hz-tone og de danske linjer, der står i scriptet. Der er ingen
film, ingen musik, ingen billeder og ingen tekst hentet udefra.

Scriptet kan køres fra hvor som helst (`bash fixtures/generer.sh` eller
`./generer.sh` indefra mappen) og tager ingen argumenter. Det kræver `ffmpeg`
(med `libx264` og `drawtext`) og `iconv`, og finder selv en skrifttype på
macOS, Linux og Windows. På en maskine hvor skrifttypen ligger et andet sted kan
den peges ud med `FONT=/sti/til/font.ttf`.

CI kører scriptet på en Linux-maskine og lægger de genererede filer i denne
mappe inden Mac-jobbet og Playwright-jobbet starter. Derfor er `ur.mp4` og
`ur.mov` **ikke** committet til repoet — kun scriptet og tekstfilerne ligger
der. Kør scriptet lokalt for at få videoerne.

## Video

| Fil | Varighed | Størrelse | Indhold |
|---|---|---|---|
| `ur.mp4` | 60 s | ca. 49 KB | 320×240, sort baggrund, stort hvidt sekundtal i midten (0–59), kort bip hvert sekund. H.264 + AAC (8 kHz, mono). |
| `ur.mov` | 20 s | ca. 17 KB | Samme ur og samme bip, kun 20 sekunder, i MOV-container. H.264 + AAC (8 kHz, mono). |

Uret viser forløbet tid i hele sekunder. Ved `t = 7,0 s` står der `7`, og den
undertekstlinje der hører til sekund 7 (nr. 8 i filen) er aktiv fra 7000 ms til
8000 ms.

Bipet ligger i det første 0,07 s af hvert sekund, så det kan bruges til at høre
om lyd og billede følges ad.

## Tekstfiler

Alle tre tekstfiler indeholder de samme 60 cues: én pr. sekund af `ur.mp4`,
fra `00:00:00` til `00:01:00`. Hver linje indeholder mindst ét af bogstaverne
æ, ø eller å, og tilsammen dækker de både små og store (æ ø å Æ Ø Å).

| Fil | Format | Kodning | Formål |
|---|---|---|---|
| `tekst.srt` | SRT, sekvensnumre, komma som decimalseparator | UTF-8 uden BOM | Grundtest af parser og synkronisering mod `ur.mp4` |
| `tekst-utf16.vtt` | WebVTT, `WEBVTT`-header, punktum som decimalseparator | UTF-16LE med BOM (`FF FE`) | Afkodning af UTF-16 og VTT-formatet |
| `tekst-1252.srt` | SRT | Windows-1252 | Afkodning af æ ø å Æ Ø Å som enkeltbytes |
| `tekst-tom.srt` | — | 0 bytes | Tom fil: parsere skal give `SubtitleParseError.empty` |
| `tekst-affald.srt` | — | UTF-8 | Volapyk uden tidsstempler: parsere skal give `SubtitleParseError.noCues` |

De tre tekstfiler med indhold giver alle samme liste af cues, når de parses.

## Brug i test

Unit-testene i `MovieBenchProTests/` læser **ingen** filer fra disk. Deres
prøver ligger som base64 direkte i Swift-filerne, så de kan køre uden at noget
skal genereres eller hentes først. Filerne her er til manuel afprøvning, til
UI-testene og til Playwright-jobbet.

UI-testene bruger `ur.mp4` via launch-argumentet `-uiTestVideoSti`, som appen
læser ved start; `ur.mp4` findes i denne mappe når CI har kørt `generer.sh`.
