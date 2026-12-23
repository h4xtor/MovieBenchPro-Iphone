# Cast på iOS 15.3.1 — undersøgelse og anbefaling

Dato: 22. december 2026. Enhed: iPad mini 4 (iOS 15.3.1). Spørgsmål: kan appen
få Chromecast på iOS 15.3.1, og hvordan?

Kilder er hentet direkte fra Google den 22-12-2026:
`googlecast/google-cast-ios-sdk` på GitHub (Package.swift for tags 4.8.6 og
4.8.4), release-notes på developers.google.com/cast/docs/release-notes,
ios_sender-dokumentationen og dl.google.com-downloadlinks. URLs står sidst.

## 1. Hvad kræver Google Cast SDK 4.8.6?

- `Package.swift` for tag **4.8.6** (og for 4.8.4, se nedenfor) i repoet
  `googlecast/google-cast-ios-sdk` siger `platforms: [.iOS(.v16)]`.
  Swift Package Manager afviser derfor pakken i et iOS 15-target.
- Release-notes for 4.8.6: *"The minimum supported iOS version has been
  increased to iOS16."* (16. juli 2026).
- iOS_sender-dokumentationen siger det samme to steder: *"The Cast framework
  supports iOS 16 and later."* Dokumentet indeholder også en ældre linje
  *"supports iOS 15 and later"* — det er en rest fra 4.8.4-æraen og modsiges
  af Package.swift og release-notes for 4.8.6.

Konklusion: **4.8.6 kan ikke bruges på iOS 15.3.1** — hverken via SPM eller
med manuelle frameworks, fordi binæren er bygget til iOS 16+.

## 2. Ældre versioner med lavere minimum

Fra Googles release-notes (iOS Sender-spor):

| Version | Minimum iOS | Bemærk |
|---|---|---|
| 4.8.6 (16-07-2026) | iOS 16 | Sidste CocoaPods-udgivelse; SPM derefter |
| 4.8.4 (12-05-2025) | iOS 15 | "minimum version supported … is now iOS 15" |
| 4.8.3 (18-04-2024) | (ikke angivet) | mellem 4.8.1 og 4.8.4 |
| 4.8.1 (11-12-2023) | iOS 14 | "minimum version supported … is now iOS 14" |
| 4.8.0 | iOS 13 | første stabile XCFramework |
| 4.7.0 (16-11-2021) | iOS 12 | droppede iOS 10/11 og 32-bit |

Vigtigt for iOS 15.3.1: **4.8.4 er den nyeste version, der officielt
understøtter iOS 15**, og den understøtter iOS 15.3.1 konkret (minimum er 15.0,
ingen øvre grænse). 4.8.4 findes stadig som officielle downloads:

- `https://dl.google.com/dl/chromecast/sdk/ios/GoogleCastSDK-ios-4.8.4_static.zip` (~23 MB)
- `https://dl.google.com/dl/chromecast/sdk/ios/GoogleCastSDK-ios-4.8.4_dynamic.zip` (~7 MB)

Begge er verificeret tilgængelige (HTTP 200) den 22-12-2026. SPM-manifestet
for 4.8.4 viser også `.iOS(.v16)` — det er en fejl i manifestet modsat
release-notes; SPM-vejen er derfor ikke brugbar til 4.8.4, men det manuelle
XCFramework-download er (det er den dokumenterede "Manual setup"-vej).

iPad mini 4 har en A8-chip (64-bit, arm64) — ikke 32-bit — så der er ingen
arkitekturblokering. Appens iOS 15-target kompilerer allerede uden GoogleCast;
med 4.8.4 indlagt ville `#if canImport(GoogleCast)`-koden også compile i
iOS 15-targetet.

## 3. Egen Cast-protokol-implementering (licens og risiko)

Der findes open source-projekter, der implementerer Cast-protokollen selv
(mDNS-opdagelse + protobuf over TLS på port 8009):

- **ChromeCastCore** (insidegui): BSD-2-Clause, sidst opdateret december 2019.
  Implementerer discovery/session/media-control til macOS. Syv år gammel —
  protokollen og receiver-adfærd har ændret sig siden.
- **Google ChromeCast-protokollen** (beskrevet i Yandex Cast-projektet,
  cast-protokol-dokumentation m.fl.): protokollen selv er ikke hemmelig, men
  der er ingen officiel gratis SDK-licens til at videresælge en uofficiel
  klient. Casts vilkår kræver brug af den officielle SDK til sender-apps.

Ærlig vurdering af størrelse/risiko ved egen implementering:

- Discovery (mDNS `_googlecast._tcp`), TLS med klient-certifikat,
  protobuf-kodning af mdi/ns-meddelelser (CASTV2), receiver-app-launch,
  media load/status-opdateringer, heartbeat/ping-pong, fejl- og
  reconnect-håndtering: mindst 2.000-4.000 linjer Swift + protobuf-afhængighed.
- Certifikatkravet alene gør det skrøbeligt: receiveren kræver TLS, og
  certifikat-/versionsændringer hos Google kan bryde klienten uden varsel.
- Vedligeholdelse: ingen officiel support, ingen garanti mod fremtidige
  receiver-opdateringer. Risikoen bæres 100 % af dette projekt.

Det er **teknisk muligt**, men stort, skrøbeligt og licensmæssigt gråt.
Det anbefales ikke til et projekt af denne størrelse.

## 4. Sammenligning af veje til iOS 15.3.1

| Vej | Virker på 15.3.1? | Arbejde | Risiko |
|---|---|---|---|
| Google Cast **4.8.4** (officiel, manuel XCFramework) | Ja | Lille: indlæg framework i iOS 15-target, samme `#if canImport(GoogleCast)`-kode virker | Lav — officiel SDK, men versionen er frosset (ingen rettelser efter 4.8.4) |
| Egen Cast-protokol (mDNS+protobuf+TLS) | Sandsynligvis | Stort (tusinder af linjer) | Høj — skrøbelig, uofficiel, vedligeholdelse nødvendig |
| Behold to IPA'er (4.8.6 på iOS 16, Cast-fri på iOS 15) | Nej (ingen Cast på 15) | Ingen | Ingen |

Yderligere forbehold ved 4.8.4-vejen:

- 4.8.4 og 4.8.6 har samme kerne-API (GCKCastContext, GCKDiscoveryManager,
  GCKRemoteMediaClient …), som denne Cast-kode bruger. Mindre
  API-forskydninger kan dog forekomme og skal verificeres ved kompilering.
- Sikkerhedsrettelser efter 4.8.4 går tabt på iOS 15-targetet. Til praktisk
  brug i hjemmet er det acceptabelt; til App Store-distribution bør det
  genovervejes.
- Release-notes nævner for 4.8.4, at `GCKErrorCodeCancelled` er tilsigtet
  adfærd (bl.a. ved afvisning af Cast-vilkår) og at appen ikke automatisk må
  retry i det tilfælde — CastControllerens reconnect-logik bør respektere
  det, hvis 4.8.4 indføres på iOS 15.

## 5. Anbefaling

Byg **ikke** en egen Cast-protokol. Hvis brugeren vil have Cast på iPad mini
4 (iOS 15.3.1), er vejen den **officielle Google Cast SDK 4.8.4** indlagt
manuelt (XCFramework fra dl.google.com) i iOS 15-targetet — samme
`#if canImport(GoogleCast)`-kode og samme kontrakt (afsnit 4c) virker så i
begge targets, og de to IPA'er kan beholdes (iOS 16 med 4.8.6 via SPM,
iOS 15 med 4.8.4 manuelt) eller samles, hvis CI kan håndtere begge frameworks.

Hvis det er acceptabelt at lade iPad mini 4 undvære Cast: behold to IPA'er
som i dag (iOS 16 med Cast, iOS 15 uden) — nul ekstra arbejde og nul risiko.

**Anbefaling: brug officiel SDK 4.8.4 på iOS 15-targetet, hvis Cast på
15.3.1 ønskes; ellers behold de to IPA'er. Byg ikke egen protokol.**

## Kilder

- https://github.com/googlecast/google-cast-ios-sdk (Package.swift, tags 4.8.6/4.8.4)
- https://developers.google.com/cast/docs/release-notes (4.8.6/4.8.4/4.8.1/4.8.0 minimums-versioner)
- https://developers.google.com/cast/docs/ios_sender (iOS 16-krav, manuel opsætning, CocoaPods-afslutning efter 4.8.4)
- https://dl.google.com/dl/chromecast/sdk/ios/GoogleCastSDK-ios-4.8.4_static.zip / _dynamic.zip (verificeret HTTP 200)
- https://github.com/insidegui/ChromeCastCore (eksempel på uofficiel protokoll-klient, BSD-2-Clause, 2019)

NOT TESTED: ingen af vejene er afprøvet på iPad mini 4 eller med et rigtigt
TV i denne undersøgelse. 4.8.4-vejen kræver CI-kompilering og enhedstest før
brug.
