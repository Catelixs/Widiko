# Plan

Wat er al is en wat er nog kan komen.

| Stap | Inhoud | Status |
|---|---|---|
| 1 | Basis: widgets op het bureaublad, editor, thema's, opslaan, herstel | Gebouwd (0.1.0) |
| 1b | Venster in de stijl van Velieko: preview van het bureaublad, 9 thema's, eigen uiterlijk, taalkeuze | Gebouwd |
| 1c | Kant-en-klare widgets in categorieën, zoeken, weer, agenda, aftellen, maan, spreuken ([bronnen](BRONNEN.md)) | Gebouwd |
| 1d | Klikbare widgets: knoppen, notitie, focustimer, gewoontes, keuzewiel, kleurenkiezer, bewegende kleuren | Gebouwd |
| 1e | Ontwerpronde: vaste maten en marges, 7 stijlen met één klik, fijne instellingen achter "Meer opties" | Gebouwd |
| 1f | Alles aanpasbaar: vorm, foto als achtergrond, klikactie, alle tekst tegelijk, achtergrond per onderdeel, eigen notaties en teksten; prullenbak in de preview | Gebouwd |
| 1g | Eenvoudiger venster: Bureaublad en Widgets toevoegen apart, instellingen in tabbladen | Gebouwd |
| 1h | Alle widgets nagekeken: grenzen per instelling en per widget, onderdelen schalen en schuiven mee met maat en vorm, terug-pijltje per instelling, "Verras me", 14 sjablonen en eigen sjablonen | Gebouwd |
| 1i | Fotoalbum (wisselt vanzelf of na een klik), GIF's, foto's op de preview slepen, rondleiding met Overslaan bij de eerste start | Gebouwd |
| 2 | Delen: `.widiko`-bestanden importeren en exporteren, complete layouts bewaren en wisselen | |
| 3 | Velieko: "Zoek een match", kleuren volgen de wallpaper, klokken zitten elkaar niet in de weg, klok van Velieko bewerken als widget, widgets achter het landschap | Gebouwd, beide kanten |
| 4 | Meer widgets, zie de ideeënlijst hieronder | Bezig |
| 5 | Bèta op GitHub: dmg, updates, uitleg | Online als 0.1.0; nog te doen: test op een andere Mac en met twee schermen |

## Uitgangspunten

100% gratis, zonder abonnement of reclame. Volledig aanpasbaar, zonder programmeren. Interactief, zuinig,
eigen bestanden, en gegevens blijven op de Mac tenzij het niet anders kan. Werkt samen met Velieko, Curviko, Iconiko, Dockiko en Nuviko.

## Ideeënlijst

| # | Widget | Status |
|---|---|---|
| 1 | Color Picker | Gebouwd: pipet, palet, HEX, RGB en HSL |
| 2 | Moodboard | Ronde B |
| 3 | Font Preview | Ronde B |
| 4 | Dynamic Gradient | Gebouwd: kleuren, snelheid, vorm. Nog niet: meekleuren met de dag |
| 5 | Photo Frame | Gebouwd: foto, fotoalbum en GIF |
| 6 | Quick Notes | Gebouwd |
| 7 | Focus Timer | Gebouwd: focus en pauze met geluid |
| 8 | Clipboard History | Ronde C. Kan wachtwoorden bevatten: standaard uit, en wat apps als geheim markeren overslaan |
| 9 | Quick Drop | Ronde B |
| 10 | Habit Tracker | Gebouwd: zeven dagen en reeks. Nog niet: maandoverzicht |
| 11 | System Monitor | Getallen, ringen en balken kunnen al. Grafieken: ronde C |
| 12 | Battery Monitor | Mac kan al. Accessoires: ronde C, alleen wat macOS doorgeeft |
| 13 | Network Monitor | Snelheid kan al. Grafiek en verbindingstype: ronde C |
| 14 | Music Controller | Ronde C, voor Muziek en Spotify. Gebruiker moet per app toestemming geven |
| 15 | Audio Switcher | Ronde C |
| 16 | Desktop Pet | Ronde D |
| 17 | Virtual Plant | Ronde D, groeit van de gewoontes |
| 18 | Decision Wheel | Gebouwd |
| 19 | Daily Quote | Gebouwd: spreuken en eigen teksten |
| 20 | Mini Games | Ronde D |
| 21 | Smart Desktop Hub | Gebouwd: knoppen voor apps, bestanden, mappen, websites en opdrachten |
| 22 | Live Wallpaper Controller | Ronde E. Velieko moet daarvoor eerst bediening van buiten krijgen |
| 23 | Desktop Theme Switcher | Ronde E, als de andere apps koppelbaar zijn |
| 24 | Interactive Canvas | De editor is dit al; stickers kunnen als afbeelding |
| 25 | Dynamic Island | Ronde D. Meldingen van andere apps kan macOS niet doorgeven |

Van de Widget Creator ontbreken alleen nog: importeren en exporteren (stap 2) en knoppen die een timer of wallpaper bedienen (ronde E).

## Hoe het in elkaar zit

- Een widget is een canvas met losse elementen (`Model.swift`). Kant-en-klare widgets
  (`Presets.swift`) gebruiken dezelfde elementen, dus alles is altijd aanpasbaar.
- Een kleur is een rol van het thema (`"accent"`) of een vaste kleur (`"#RRGGBBAA"`).
  Velieko wordt in stap 3 gewoon een extra bron voor het thema.
- Elke widget heeft een eigen venster op `desktopWindow + 1`: boven de wallpaper (en Velieko),
  onder de bureaubladsymbolen. Een widget waarop je kunt klikken ligt boven die symbolen, anders vangt Finder elke klik.
- Wat mensen met widgets doen (notities, vinkjes, timers, kleuren) staat in `contents.json` (`Interactive.swift`), los van het ontwerp en van Herstel.
- Voeg tijdens een sleepbeweging geen views toe en haal er geen weg (maak ze onzichtbaar), anders stopt het slepen.
- Geef een klasse aan een view als `@ObservedObject`, niet als `let`: anders ververst het beeld niet.
- Het uiterlijk van het venster (`Look.swift`) gebruikt dezelfde namen en waarden als Velieko, zodat
  Widiko het kan overnemen. De preview leest welke wallpaper Velieko toont (`Wallpaper.swift`) en schrijft daar nooit.
- Nieuwe instellingen krijgen een standaardwaarde in `init(from:)`, zodat oude bestanden blijven werken.
- Gebruik `@Local` in plaats van `@State`: de Command Line Tools missen die macro.

## Samenwerking met Velieko

Alles gebeurt op deze Mac; geen van beide apps schrijft in de instellingen van de ander.

- **Velieko naar Widiko**: Widiko leest `Velieko/settings.json` en merkt elke wijziging meteen (`Neighbour.swift`): de wallpaper per scherm en de plek van de klok.
- **Widiko naar Velieko**: `Widiko/desktop.json` bevat alleen de plekken van de zichtbare widgets, per scherm van 0 tot 1. Velieko zoekt met "Zoek een match" een klok die daar niet op staat.
- **Klok bewerken**: Widiko vraagt met `…velieko.clock.ask` of dat kan, Velieko antwoordt met `…clock.ready`. Een wijziging gaat met `…clock.change`: alleen de instellingen die anders zijn (`patch`, JSON), en `isLast` als er bewaard mag worden. Velieko controleert alles zoals een beschadigd bestand. Een oudere Velieko antwoordt niet; dan legt Widiko dat uit.
- **Achter het landschap**: `Sky.swift` zoekt de lucht of de persoon op dezelfde manier als Velieko, zodat klok en widgets op dezelfde plek worden afgedekt. Niet bij wallpapers die met de muis meebewegen.
- De eerste start is een leeg bureaublad met een rondleiding (`Tour.swift`); daarna kiest de gebruiker zelf, of begint met een voorbeeld. Staat Velieko's klok er al, dan komt er geen tweede bij.
- Het icoon in de menubalk kan uit (`showsMenuIcon`). Dan opent de app openen meteen het venster, behalve bij inloggen en na een update.
- `VeliekoDrawing.swift` tekent de klok precies zoals `ClockDrawing` in Velieko. Verandert daar iets, dan ook hier.
- Draait er nog een oude Velieko terwijl de app al vernieuwd is, dan biedt Widiko "Velieko opnieuw starten" aan.

## Grenzen

`Limits.swift` bepaalt per onderdeel en per widget hoe ver een instelling kan. Het ontwerp zelf valt er altijd binnen. `--snapshot <map> --extremes` tekent elke widget met alles op zijn uiterste, met `--templates` erbij alle sjablonen.

## Ontwerpregels voor kant-en-klare widgets

- Maten: klein 170×170, breed 356×170, plat 356×77 (of 170×77), groot 356×356. Met 16 punten ertussen sluiten ze op elkaar aan.
  Uitzonderingen: notitie, keuzewiel, polaroid en widgets zonder achtergrond.
- Marge 18 tot 22 punten. Eén ding is het grootst; bijschriften zijn 12 tot 15 punten in zachte tekst.
- Kleuren zijn rollen van het thema, behalve waar een vaste kleur iets betekent (zon, regen, plakbriefje).
- Het moet kloppen in alle 8 thema's, licht en donker: bekijk ze met `--snapshot`.
- Nieuwe instelling? Zet hem achter "Meer opties", tenzij bijna iedereen hem gebruikt.

## Regels voor het venster

- Eén taak per pagina: Bureaublad (wat er staat), Widgets toevoegen (kiezen), aanpassen (één widget).
- Eén opvallende knop per pagina. Rechts staat alleen wat bij de keuze hoort.
- Aanpassen: links het voorbeeld met daaronder de onderdelen, rechts tabbladen
  (widget: Stijl, Tekst, Achtergrond, Meer; onderdeel: Inhoud, Uiterlijk, Plaats).
- Nieuw soort onderdeel? Zet het ook in een groep van `AddPart` (`MainView.swift`); de zelftest controleert dat.

## Voor elke release: bug hunten

1. Wat is er nieuw of veranderd, en waar raakt dat aan? Alleen dat opnieuw nalopen, met frisse blik; de rest gold al als goed.
2. `--self-test`, `--settings-test`, `--mouse-test` en `--snapshot` draaien en de beelden echt bekijken.
3. Met Velieko erbij: beide testversies met `WIDIKO_PARTNER` gelijk aan de testmap van Velieko (`CFFIXED_USER_HOME`).
4. Verbruik meten met het venster dicht. Ter vergelijking (22 december 2026, twee widgets): 26 MB geheugen en ongeveer 0,1% processor.
   Meters meten alleen wat te zien is: op het bureaublad (`occlusionState`) of in het open venster. Foto's worden zo klein als kan geladen.
5. Melden wat er gevonden is, repareren, en 2 herhalen.

## Een versie uitbrengen

1. Bug hunten (hierboven) en `VERSION` en `BUILD` in `Scripts/build-app.sh` ophogen.
2. `Scripts/make-dmg.sh` maakt `dist/Widiko.dmg`.
3. Release op GitHub met tag `v<versie>` en precies `Widiko.dmg` als bestand. Niet als *pre-release* aanvinken: dan vindt de app hem niet (zet "Beta" in de titel).

De app zoekt één keer per dag en vervangt zichzelf pas na een klik, als de controlesom van GitHub klopt (`Updater.swift`). Testen kan met een debug-build, `WIDIKO_UPDATE_TEST=<adres>` en `--update-now`.

## Testen

- `--self-test` controleert opslaan, herstel, kalender en meters.
- `--snapshot <map>` maakt afbeeldingen van alle widgets en elke pagina.
- `--settings-test` (debug-build, met `WIDIKO_HOME`, ± 2 minuten) bedient elke instelling van elk onderdeel van elke widget en kijkt of het beeld verandert. Doet een instelling niets, dan hoort hij grijs te zijn met een reden: die staan in `Reasons.swift`.
- `--mouse-test` klikt en sleept in het venster (alleen met `WIDIKO_HOME`). De plekken staan in de code: pas ze aan als de indeling verandert. De test draait daarom altijd in het Nederlands.
- `--plan-test <map> <wallpapers…>` (debug-build, met `WIDIKO_HOME`) tekent wat "Richt mijn bureaublad in" van elke foto of video maakt, en controleert overlap. Bekijk de beelden na elke wijziging in `Arranger.swift`.
- `--screens-test` (debug-build, met `WIDIKO_HOME` en twee schermen) verplaatst en kopieert tussen schermen. Koppel het tweede scherm los bij `UNPLUG` en weer aan bij `CONNECT`.
- `WIDIKO_EXTRA_SCREEN=<naam>` (debug-build) toont het venster alsof er een tweede scherm is.
- `WIDIKO_WALLPAPER=<foto>` toont die foto in de preview in plaats van je eigen wallpaper.
- Zet `WIDIKO_HOME=<map>` om niet met je eigen widgets te testen.
