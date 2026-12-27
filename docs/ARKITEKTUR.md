# MovieBenchPro-Iphone — arkitektur og fælles aftaler

Dette dokument er kontrakten mellem de fire dele. Ændringer her skal aftales med orkestratoren, fordi de rammer både den native app og hjemmeside-appen.

## 1. Hvad vi bygger

En videoafspiller til egne filer og egne links. Dansk brugerflade, mørkt design, iPhone og iPad, stående og liggende.

**Native app (SwiftUI):**

| Target | Minimum | Chromecast | Filnavn i CI |
|---|---|---|---|
| `MovieBenchPro` | iOS 16.0 | Ja (SDK 4.8.6 via SPM) | `MovieBenchPro-ios16.ipa` |
| `MovieBenchProLegacy` | iOS 15.0 | Ja (SDK 4.8.4, XCFramework) | `MovieBenchPro-ios15.ipa` |
| `MovieBenchPro17` | iOS 27.0, kun iPhone | Ja (SDK 4.8.6 via SPM) | `MovieBenchPro-iphone17.ipa` |

`MovieBenchPro17` er beskrevet i afsnit 12. Resten af dette afsnit handler om de to første.

Begge targets bygges af **samme kildekode** og har Chromecast. Forskellen er kun SDK-udgaven: iOS 16-targetet bruger Google Cast SDK 4.8.6 via Swift Package Manager, mens iOS 15-targetet linker det manuelle XCFramework 4.8.4 (MinimumOSVersion 15.0), fordi 4.8.6 kræver iOS 16. Al Cast-kode ligger bag `#if canImport(GoogleCast)`, så den samme kode virker i begge targets uden at der findes to kopier af noget andet.

**PWA:** statisk side, ingen backend, ingen sporing.

## 2. Afspilningstilstande — den fælles tilstandsmaskine

Begge apps bruger præcis disse tilstande, med disse danske tekster i brugerfladen:

| Tilstand | Dansk tekst |
|---|---|
| `idle` | Klar |
| `connecting` | Forbinder… |
| `loading` | Indlæser… |
| `playing` | Afspiller |
| `paused` | Pause |
| `seeking` | Spoler |
| `reconnecting` | Genforbinder… |
| `stopped` | Stoppet |
| `error` | Fejl |

Overgange:

```
idle -> loading -> playing <-> paused
                 playing -> seeking -> playing
                 any     -> reconnecting -> playing   (højst 3 gange)
                 any     -> error                     (efter 3. forsøg)
                 any     -> stopped                   (brugeren stopper)
```

Regler:

- **Højst tre genforsøg.** Det fjerde stop giver `error` med en dansk forklaring.
- **Ingen automatisk genstart.** En video på pause må ikke starte af sig selv. `reconnecting` må kun genoptage, hvis den var `playing` da forbindelsen faldt.
- **Ingen dobbelt lyd.** Når TV'et spiller, skal telefonen være tavs og ikke afspille samme fil. Når cast stopper, genoptager telefonen ikke af sig selv.
- **Skal klones så tæt på .apk som muligt. Designet må selvfølgelig gerne være anderledes og nemmere. Men kildekoden ift. indhold og funktioner til at få siderne mv. frem skal bibeholdes. 

## 3. Afspilnings-ID — reglen der forhindrer gamle svar

Hver indlæsning, hvert hop i tiden og hver ny cast-session får et nyt, stigende ID (`UInt64` / `number`).

```
loadSession += 1
let mine = loadSession
... async arbejde ...
guard mine == loadSession else { return }   // ellers kast svaret væk
```

Alt asynkront — netværkssvar, statusopdateringer fra TV'et, undertekstopslag — bærer det ID, det blev startet med. Et svar med et gammelt ID må **aldrig** røre brugerfladen. Det er den fejl, der får en ny video til at hoppe tilbage til den forriges position.

## 4. Undertekster — den fælles model

```swift
struct Cue { let startMs: Int; let endMs: Int; let text: String }
```

- Tider er **millisekunder fra filens start**, heltal.
- Forskydning gemmes **separat** og lægges på ved visning. Den bages aldrig ind i cues, så brugeren kan skrue frem og tilbage uden at ødelægge filen.
- Forskydning: ±0,1 s trin, område −60 s til +60 s.
- Størrelse: 4 trin (Lille, Normal, Stor, Ekstra stor) som skaleres med skærmen.

### Tekstafkodning — rækkefølgen må ikke ændres

1. BOM i starten: `EF BB BF` → UTF-8. `FF FE` → UTF-16LE. `FE FF` → UTF-16BE.
2. Erklæret charset, hvis kilden oplyser et (kun relevant for links).
3. Nul-byte-heuristik på de første 256 bytes: mange nuller på lige/ulige pladser → UTF-16BE/LE.
4. Streng UTF-8-afkodning. Virker den ikke:
5. **Windows-1252.**

Æ, ø og å skal komme korrekt ud i alle fem tilfælde. En fil, der ikke kan læses, giver en dansk fejlbesked — aldrig tom skærm.

### Formater

- Ind: SRT og WebVTT. Begge parses af samme parser; VTT's `WEBVTT`-header og `NOTE`-blokke springes over.
- Ud (til TV): WebVTT genereret fra cues med forskydning pålagt.

### 4b. Swift-API — den præcise samling mellem undertekster og afspiller

Builder 4 ejer filerne under `MovieBenchPro/Sub/`. Builder 1 kalder dem og må ikke ændre signaturerne. Disse signaturer er faste:

```swift
public struct SubtitleCue: Equatable, Sendable {
    public let startMs: Int
    public let endMs: Int
    public let text: String
    public init(startMs: Int, endMs: Int, text: String)
}

public enum SubtitleParseError: Error, Equatable {
    case empty          // filen var tom
    case unreadable     // kunne ikke afkodes
    case noCues         // ingen gyldige tekstlinjer
}

public enum SubtitleParser {
    /// Afkoder rå bytes efter rækkefølgen i afsnit 4, og parser SRT eller VTT.
    public static func parse(data: Data) throws -> [SubtitleCue]
    /// Kun afkodningen, til test.
    public static func decode(data: Data, declaredCharset: String?) -> String
    /// Cues med forskydning pålagt, som WebVTT til TV'et.
    public static func toWebVTT(_ cues: [SubtitleCue], shiftMs: Int) -> String
    /// Forskydning anvendt som en ny liste. Cues der ender før 0 droppes.
    public static func shift(_ cues: [SubtitleCue], byMs: Int) -> [SubtitleCue]
}

public struct SubtitleTimeline: Equatable {
    public var cues: [SubtitleCue]
    public var shiftMs: Int        // -60_000 ... 60_000
    public var isEnabled: Bool
    public var sizeStep: Int       // 0 ... 3
    public init(cues: [SubtitleCue])
    /// Den tekst der skal stå på skærmen ved tiden `ms`, eller nil.
    public func activeText(atMs ms: Int) -> String?
}
```

### 4c. Swift-API — den præcise samling mellem Cast og afspiller

Builder 2 ejer filerne under `MovieBenchPro/Cast/`. Hele mappen er pakket i `#if canImport(GoogleCast)`, så den samme kode kompilerer i begge targets (iOS 16 med SPM-pakken 4.8.6, iOS 15 med det manuelle XCFramework 4.8.4). Builder 1 kalder kun det her, og alt er tilgængeligt i begge targets via en tynd, ikke-guardet bro:

```swift
public struct CastDevice: Identifiable, Equatable {
    public let id: String
    public let name: String
}

public enum CastState: Equatable {
    case idle, connecting, loading, playing, paused, seeking, reconnecting, stopped
    case error(String)   // dansk besked fra fejltabellen
}

@MainActor
public protocol CastingControlling: AnyObject, ObservableObject {
    var devices: [CastDevice] { get }
    var state: CastState { get }
    var isSubtitleActive: Bool { get }
    /// Sand når TV'ets afspilningstid har flyttet sig mindst én gang.
    var hasStartedOnTV: Bool { get }

    func startDiscovery()
    func stopDiscovery()
    func connect(to device: CastDevice)
    func load(url: URL, title: String, startMs: Int, cues: [SubtitleCue], shiftMs: Int)
    func play()
    func pause()
    func seek(toMs: Int)
    func setSubtitleEnabled(_ on: Bool)
    func stop()
}
```

`CastController` (den rigtige implementering) findes i begge targets (SDK 4.8.6 på iOS 16 via SPM, SDK 4.8.4 på iOS 15 via XCFramework). `MovieBenchPro/Cast/CastBridge.swift` er **ikke** guardet og giver Builder 1 et stabilt navn:

```swift
enum CastAvailability {
    static var isSupported: Bool   // true i begge targets, når GoogleCast er linket
    @MainActor static func make() -> (any CastingControlling)?
}
```

I begge targets returnerer `make()` den rigtige controller og `isSupported` er `true`, så Cast-knappen vises i begge udgaver. Kun hvis Google Cast-modulen helt mangler (fremtidig target uden SDK), returnerer `make()` `nil` og `isSupported` er `false` — da skjules Cast-knappen helt i brugerfladen.

## 5. Fejlbeskeder — én tabel, begge apps

| Kode | Dansk besked |
|---|---|
| `unsupportedFormat` | Formatet kan ikke afspilles. Prøv en MP4-, MOV- eller HLS-fil. |
| `fileUnreadable` | Filen kunne ikke åbnes. Kontrollér, at den stadig findes. |
| `networkFailed` | Kunne ikke hente videoen. Kontrollér dit netværk. |
| `httpError` | Serveren svarede med en fejl. Linket virker ikke. |
| `subtitleUnreadable` | Tekstfilen kunne ikke læses. Prøv en anden fil. |
| `subtitleEmpty` | Der var ingen tekstlinjer i filen. |
| `castNotFound` | Der blev ikke fundet nogen TV på netværket. |
| `castFailed` | Kunne ikke forbinde til TV'et efter tre forsøg. |
| `castLost` | Forbindelsen til TV'et blev afbrudt. |
| `castNoSubtitle` | TV'et kunne ikke vise tekstsporet. |
| `localServerFailed` | Kunne ikke dele filen med TV'et. |
| `subtitleSearchFailed` | Søgningen gav intet. Kontrollér din nøgle og dit netværk. |
| `speechNotFound` | Der blev ikke fundet tale i filmen. |
| `translationUnsupported` | Telefonen kan ikke oversætte til dansk. |
| `subtitlesNeedFile` | Det virker kun med MP4- og MOV-film, ikke med HLS-links. |
| `subtitleMakingFailed` | Det lykkedes ikke. Hold appen åben, og prøv igen. |
| `noWiFi` | Telefonen er ikke på Wi-Fi. Slå det til, og prøv igen. |
| `diskFull` | Der er ikke plads nok på telefonen. |

De seks sidste bruges kun i `MovieBenchPro17`.

Ingen fejl må ende som en sort skærm uden tekst.

## 6. Lagring — kun på enheden

| Data | Native | PWA |
|---|---|---|
| Fortsæt hvor du slap | `Codable` JSON i Application Support | IndexedDB |
| Historik | samme | samme |
| Favoritter | samme | samme |
| Undertekstforskydning pr. film | samme | samme |
| Indstillinger | `UserDefaults` | IndexedDB |
| Undertekst-API-nøgle | **Keychain** | findes ikke i PWA'en |

Intet forlader enheden. Ingen analytics, ingen crash-rapportering, ingen tredjeparts-sporing.

## 7. Design — mørke farver

| Token | Værdi | Bruges til |
|---|---|---|
| `bg` | `#08090F` | baggrund |
| `surface` | `#11152A` | paneler |
| `surfaceAlt` | `#1A2035` | knapper, ikke-fokus |
| `accent` | `#7B5CFF` | primær handling |
| `accentAlt` | `#9151CC` | gradient-slut |
| `text` | `#FFFFFF` | brødtekst |
| `textDim` | `#BCC2DE` | sekundær tekst |
| `danger` | `#FF9AAF` | stop, fejl |

Kontrast mindst 4,5:1 for brødtekst. Knapper mindst 44×44 pt / 44×44 px.

## 8. Hvad der må bygges — spejling af `h4xtor/MovieBenchPro` (Android → iOS og PWA)

Disse ting må findes i koden, og skal fungere stabilt:

- **Katalog og spejle (`Catalog`, `Site`, `CatalogView`):** Samme 4 sektioner, 28 sider og spejladresser som `Catalog.java`, med live søgefilter, senest brugte (recents), responsivt gitter (2/3/4/5 kolonner) og valg af spejl.
- **Indbygget webafspiller (`WebPlayerView`):** `WKWebView` med `WKUserScript` på alle frames (spejl af `FrameAgent`), reklame-/popup-blokering via `StreamFilter`, og opsamling af videostrømme (`.m3u8`, `.mpd`, `.mp4`, `.mkv`, `.webm`, `.mov`) og undertekstfiler (`.vtt`, `.srt`). En opsamlet strøm kan sendes direkte til den native afspiller eller til Chromecast med danske undertekster.
- **URL-klassificering (`StreamFilter`):** Ren Swift- (og JS-)port af `StreamFilter.java`: `typed`, `isTyped`, `isTypedPlaylist`, `isStream`, `isOldFile`, `isInitSegment`, `siblingPlaylists`, `isCaptured`, `isAd` og `safe` (stripper query/fragment før visning og log).
- **Titelgenkendelse (`TitleParser`):** Port af `TitleParser.java` til at trække filmtitel, år og sæson/episode ud af filnavn eller sidetitel til undertekstsøgning.
- **Udvidet omfang (fra brugerens opdatering):** Omkodning af MKV/AVI/DTS, talegenkendelse og automatisk oversættelse er nu også tilladt i projektet, når kerneflowet er stabilt.
- **Fælles regler:** Ingen hemmeligheder eller API-nøgler i kode/logs; OpenSubtitles-nøglen bliver kun i Keychain; query-tokens i stream-URL'er logges aldrig (brug altid `StreamFilter.safe`).
- **PWA-begrænsning:** En browser kan af sikkerhedsgrunde (Same-Origin Policy) ikke opsnappe netværkstrafik fra cross-origin iframes. PWA'en spejler derfor kataloget, spejlene, søgefilteret og senest brugte, åbner valgte sider direkte, og har fortsat "Indsæt link" + "Åbn video" + undertekster.

## 9. Cast — de hårde krav

- Google Cast SDK 4.8.6 via Swift Package Manager, produkt `GoogleCastDynamic`, i iOS 16-targetet; Google Cast SDK 4.8.4 som manuelt XCFramework (`Vendor/GoogleCastSDK/GoogleCast.xcframework`, hentet af CI) i iOS 15-targetet, så Cast også virker på iOS 15.3.1.
- Modtager: Googles **Default Media Receiver** (`CC1AD845`). Ingen egen registrering, ingen betaling.
- Lokale filer deles af en lille HTTP-server i appen, der kun svarer på den ene valgte fil. Serveren stopper, når cast stopper.
- Undertekster sendes som et WebVTT-tekstspor, som TV'et henter fra samme server.
- **"Dansk aktiv" må først vises**, når TV'et melder, at tekstsporet faktisk er aktivt (`GCKMediaTextTrackStyle` / aktivt spor-ID bekræftet).
- **Cast er først lykkedes, når TV'ets afspilningstid har flyttet sig.** Ikke når forbindelsen er oprettet.
- Telefonen bliver fjernbetjening: play/pause, ±30 s, tidslinje, undertekst til/fra, stop.
- Ved hop i tiden vises den ønskede position straks, og bekræftes når TV'ets tid lander inden for 3 s. Ellers falder den tilbage til TV'ets faktiske tid.

## 10. Testklip

Vi genererer selv tre klip med `ffmpeg` i CI og lægger dem i repoet under `fixtures/` (kun de små):

| Fil | Indhold | Formål |
|---|---|---|
| `ur.mp4` | 60 s, sort baggrund, hvidt ur der tæller sekunder, bip hvert sekund, indbrændt dansk tekst | synkronisering og underteksttest |
| `ur.mov` | 20 s, samme ur | MOV-afspilning |
| `tekst.srt` | dansk tekst der matcher uret, UTF-8 | grundtest |
| `tekst-utf16.vtt` | samme, UTF-16LE med BOM | afkodningstest |
| `tekst-1252.srt` | samme, Windows-1252 med æ/ø/å | afkodningstest |

Klipene er under 200 KB hver. Intet materiale, vi ikke selv har lavet.

## 10b. Accessibility-identifikatorer — kontrakten mellem app og UI-test

Builder 1 sætter `.accessibilityIdentifier` på hvert element herunder. Builder 4 skriver kliktest imod præcis disse navne. Stavningen må ikke afvige.

**Skærme**

| Identifikator | Skærm |
|---|---|
| `skaerm.bibliotek` | Forsiden med historik og favoritter |
| `skaerm.spiller` | Afspilleren |
| `skaerm.indstillinger` | Indstillinger |
| `skaerm.import` | Import af fil eller link |
| `skaerm.cast` | Valg af TV |

**Bibliotek**

| Identifikator | Element |
|---|---|
| `bibliotek.importvideo` | Knap: Åbn video |
| `bibliotek.importlink` | Knap: Indsæt link |
| `bibliotek.historik` | Liste: Historik |
| `bibliotek.favoritter` | Liste: Favoritter |
| `bibliotek.tom` | Tekst når listen er tom |

**Afspiller**

| Identifikator | Element |
|---|---|
| `spiller.afspil` | Afspil / Pause (skifter navn) |
| `spiller.tilbage30` | −30 sekunder |
| `spiller.frem30` | +30 sekunder |
| `spiller.tidslinje` | Tidslinje |
| `spiller.fuldskaerm` | Fuldskærm |
| `spiller.status` | Tekst med tilstanden, fx "Afspiller" |
| `spiller.fejl` | Fejlbesked, når der er en fejl |
| `spiller.tekst` | Undertekstlaget |

**Undertekster**

| Identifikator | Element |
|---|---|
| `tekst.til` | Slå undertekster til/fra |
| `tekst.stoerre` | Større tekst |
| `tekst.mindre` | Mindre tekst |
| `tekst.frem` | Skub teksten frem (+0,1 s) |
| `tekst.tilbage` | Skub teksten tilbage (−0,1 s) |
| `tekst.forskydning` | Viser forskydningen, fx "+0,3 s" |
| `tekst.sprog` | Sprog i filmen (kun `MovieBenchPro17`, som de næste) |
| `tekst.lavdansk` | Lav danske undertekster |
| `tekst.airplay` | Gør klar til AirPlay med tekst |
| `tekst.stop` | Stop arbejdet |
| `tekst.danskstatus` | Hvor langt arbejdet er, eller hvad der gik galt |

**Cast**

| Identifikator | Element |
|---|---|
| `cast.knap` | Åbn TV-valg |
| `cast.enhed` | Én enhed i listen |
| `cast.forbind` | Forbind til valgt enhed |
| `cast.stop` | Stop cast |
| `cast.dansk` | "Dansk aktiv" — vises først når TV'et bekræfter sporet |
| `cast.status` | Cast-tilstand |

**Indstillinger**

| Identifikator | Element |
|---|---|
| `indstillinger.tekststoerrelse` | Standardstørrelse på undertekster |
| `indstillinger.noegle` | Felt til OpenSubtitles-nøgle |
| `indstillinger.gemnoegle` | Gem nøglen i Keychain |
| `indstillinger.sletnoegle` | Slet nøglen |
| `indstillinger.ryddata` | Slet historik og favoritter |

## 11. Branches og ejerskab
| Branch | Ejer | Filer |
|---|---|---|
| `apple` | Builder 1 | `MovieBenchPro/` (SwiftUI, afspilning, import, AirPlay, PiP, IPA) |
| `cast` | Builder 2 | `MovieBenchPro/Cast/` (kun filer under denne mappe) |
| `pwa` | Builder 3 | `pwa/` |
| `tekst-test` | Builder 4 | `MovieBenchPro/Sub/`, `MovieBenchProTests/`, `MovieBenchProUITests/`, `fixtures/` |
| `ci` | Orkestrator | `.github/` |

Ingen redigerer filer uden for sin egen mappe uden at spørge. Ingen godkender sit eget arbejde. Reviewer læser alt og skriver ingen produktionskode.

## 12. iPhone 17-udgaven — `MovieBenchPro17`

Udgaven bruger den samme afspiller, det samme bibliotek og den samme Cast-kode som de andre. Det nye ligger i `MovieBenchPro/IPhone17/`, og flaget `IPHONE17` vælger det til i `RootView` og `PlayerView`. `Catalog`, `Site`, `CatalogView` og `WebPlayer*` er ikke med.

| Fil | Opgave |
|---|---|
| `LocalSpeech.swift` | Filmens lyd bliver til ord med tider (`SpeechAnalyzer`) |
| `SubtitleBuilder.swift` | Ord bliver til sætninger og læselige tekster på højst to linjer |
| `TVFilm.swift` | Teksten lægges ind i en kopi af filmen |
| `DanishText.swift` | Styrer det hele: sprog, oversættelse, kopi, deling og fejl |
| `DanishTextPanel.swift` | Knapperne under afspilleren |

Regler:

- **Alt sker på telefonen.** Lyd og tekst sendes ikke ud. iOS henter selv sprogpakkerne første gang.
- **Hver sætning oversættes for sig** og beholder sin egen tid.
- **AirPlay kræver tekst i filen.** TV'et henter selv filmen, så tekst, som telefonen tegner oven på billedet, kommer ikke med. Kopien får derfor et `tx3g`-spor med sproget `dan`. Sporet har ingen huller: når ingen taler, ligger der en tom tekst.
- **Målet er Apple TV 3.** Kan den ikke spille filmen (HEVC, over 1080p, H.264 over level 4.1 eller anden lyd end AAC), bliver kopien omkodet til H.264 i 1080p. Ellers kopieres billede og lyd uændret.
- **`currentURL` peger altid på den oprindelige film**, også når kopien spiller. Chromecast og biblioteket bruger derfor stadig originalen.
- Kopien slettes, når afspilleren lukkes.
