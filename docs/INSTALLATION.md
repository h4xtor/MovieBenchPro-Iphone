# Installér MovieBenchPro på din iPad

Denne guide er til dig, der sidder ved en Windows-computer og vil have appen over på din iPad eller iPhone. Du skal ikke kunne kode.

## Hvad du får

Fra GitHub Actions ligger der tre filer:

| Fil | Kræver | Chromecast |
|---|---|---|
| `MovieBenchPro-ios16-unsigned.ipa` | iOS 16 eller nyere | Ja (Google Cast SDK 4.8.6) |
| `MovieBenchPro-ios15-unsigned.ipa` | iOS 15 eller nyere | Ja (Google Cast SDK 4.8.4) |
| `MovieBenchPro-iphone17-unsigned.ipa` | iPhone med iOS 27 | Ja (Google Cast SDK 4.8.6) |

**Til din iPad mini 4 skal du bruge `ios15`-filen.** Din iPad kan højst køre iOS 15.8. Begge udgaver har Chromecast: iOS 16-udgaven bruger Google Cast SDK 4.8.6, og iOS 15-udgaven bruger den ældre officielle SDK 4.8.4, som stadig understøtter iOS 15. Alt andet er identisk.

Filerne er **usignerede**. Det betyder, at de ikke kan installeres, som de ligger. Du skal selv signere dem med dit Apple-id, og det gør du med Sideloadly. Det tager cirka fem minutter første gang.

## Hvad du skal bruge

- En Windows-computer med internet
- Dit Apple-id og din adgangskode
- En kabel til iPad'en (Lightning eller USB-C)
- iTunes fra Apple, hvis du ikke allerede har det — Sideloadly bruger det til at snakke med telefonen

## Trin for trin

### 1. Hent IPA-filen

1. Gå til https://github.com/h4xtor/MovieBenchPro-Iphone/actions
2. Vælg den nyeste kørsel af **ios**, hvor der står en grøn flueben
3. Scroll ned til **Artifacts** nederst på siden
4. Hent `ipa`
5. Pak zip-filen ud. Du har nu `MovieBenchPro-ios15-unsigned.ipa`

### 2. Hent Sideloadly

1. Gå til https://sideloadly.io
2. Hent Windows-versionen
3. Installér den

### 3. Slut iPad'en til

1. Sæt kablet i
2. Lås iPad'en op, og tryk **Tillad** når den spørger, om computeren må få adgang
3. Åbn Sideloadly. Din iPad skal nu stå øverst i vinduet

### 4. Signér og installér

1. Træk `MovieBenchPro-ios15-unsigned.ipa` ind i Sideloadly, eller tryk på IPA-ikonet og vælg filen
2. Skriv dit Apple-id i feltet **Apple ID**
3. Lad feltet til adgangskode stå tomt. Sideloadly spørger selv senere — det er sikrere, og dit kodeord bliver ikke gemt i et felt
4. Tryk **Start**
5. Skriv din adgangskode, når du bliver spurgt
6. Har du to-trins-bekræftelse slået til, spørger Sideloadly efter en kode. Den får du på din iPhone eller iPad

Sideloadly signerer nu appen og lægger den over på iPad'en. Det tager et par minutter.

### 5. Stol på appen

Første gang du åbner den, siger iOS, at udvikleren ikke er betroet. Det er normalt for en app, du selv har signeret.

1. Åbn **Indstillinger** på iPad'en
2. Gå til **Generelt** → **VPN og enhedsadministration**
3. Tryk på dit Apple-id under **Udviklerapps**
4. Tryk **Stol på "..."**
5. Åbn appen igen

På iOS 16 og nyere skal du også slå **Udviklertilstand** til:

1. **Indstillinger** → **Privatliv og sikkerhed**
2. Scroll ned til **Udviklertilstand**
3. Slå den til, og genstart iPad'en

## iPhone 17-udgaven

Den installeres på samme måde. Der er tre forskelle:

- I trin 1 vælger du kørslen **iphone17** og henter `ipa-iphone17`.
- Telefonen skal have iOS 27. Se efter under **Indstillinger** → **Generelt** → **Softwareopdatering**.
- Appen hedder **MovieBench 17** på hjemmeskærmen og kan ligge ved siden af den gamle.

Sådan får du dansk tekst på TV'et:

1. Åbn en film i appen, og rul ned under afspilleren.
2. Vælg det sprog, der tales i filmen.
3. Tryk **Lav danske undertekster**. Første gang spørger iOS, om den må hente sprogene. Sig ja. Hold appen åben, til den er færdig.
4. Tryk **Gør klar til AirPlay med tekst**, og vent på beskeden "Klar".
5. Tryk på AirPlay-knappen ved siden af afspilningsknapperne, og vælg dit TV. Telefonen og TV'et skal være på samme Wi-Fi.

Har du allerede en dansk tekstfil, så åbn den med **Tekstfil**, og spring trin 2 og 3 over.

Filmen skal være en MP4- eller MOV-fil eller et direkte link til en. Appen laver en midlertidig kopi, så der skal være plads til filmen en gang mere. En film i HEVC eller 4K bliver omkodet, og det tager længere tid.

## Det skal du vide om et gratis Apple-id

- Appen holder i **7 dage**. Derefter skal du signere den igen med Sideloadly. Det er Apples regel for gratis udviklerkonti, ikke noget vi kan omgå.
- Du kan højst have **3 sideloadede apps** ad gangen på et gratis Apple-id.
- Har du en betalt Apple Developer-konto, holder appen i et år i stedet.

## Hvis det driller

**"Appen kunne ikke installeres"**
Prøv igen med et nyt kabel eller en anden USB-port. Tjek at iPad'en er låst op, og at du har trykket Tillad.

**"Kunne ikke verificere appen"**
Du har ikke stollet på udvikleren endnu. Se trin 5.

**"Appen er ikke længere tilgængelig"**
Der er gået 7 dage. Signér den igen med Sideloadly.

**Appen åbner og lukker med det samme**
Slet appen på iPad'en, og installer den igen. Sker det stadig, så skriv det til mig — så kigger vi på loggen.

**"This device is not supported"**
Du har hentet `ios16`-filen til en iPad, der kun kan køre iOS 15. Hent `ios15`-filen i stedet.

## Hvad du selv skal prøve bagefter

Nogle ting kan jeg ikke teste for dig, fordi de kræver dit TV, dit netværk og dit batteri:

- **Chromecast** — i begge udgaver (`ios16` bruger Google Cast SDK 4.8.6, `ios15` bruger SDK 4.8.4). Tænd TV'et, sørg for at iPad og TV er på samme Wi-Fi, og prøv at forbinde. Vigtigt: appen skal vise "Dansk aktiv" på TV'et, og lyden skal kun komme fra TV'et, ikke fra iPad'en samtidig.
- **AirPlay** — virker i begge udgaver, hvis du har en Apple TV eller en AirPlay-venlig skærm.
- **Billede-i-billede** — start en video, tryk hjem-knappen, og se om den lille boks dukker op.
- **Batteri** — hvor meget strøm en lang film tager. Det kan kun måles på din egen enhed.
- **Installation** — om appen faktisk ligger på hjemmeskærmen og åbner uden kabel.

Skriv tilbage, hvad der virker, og hvad der ikke gør. Så retter vi det.
