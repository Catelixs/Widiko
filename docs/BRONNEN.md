# Bronnen en rechten

Uitgezocht in december 2026. Dit is geen juridisch advies; controleer de voorwaarden opnieuw voor een grote uitgave.

## Regels voor widgets in Widiko

- Een idee of functie (een klok, een weerwidget) mag iedereen maken. Code, afbeeldingen en een uitgewerkt ontwerp van een ander niet zomaar overnemen.
- Alle kant-en-klare widgets zijn zelf ontworpen. Er is geen code of beeld van andere widgets gebruikt.
- Geen licentie bij een project op GitHub betekent: niet overnemen. MIT, Apache-2.0 en CC0 mogen wel, meestal met naamsvermelding (niet bij CC0).
- Geen merklogo's, stripfiguren of namen van anderen in kant-en-klare widgets.

## Wat Widiko gebruikt

| Onderdeel | Bron | Voorwaarden |
|---|---|---|
| Weer en plaatsen zoeken | [Open-Meteo](https://open-meteo.com/en/terms) | Gegevens CC BY 4.0: bron noemen, link naar de bron waar het weer te zien is, link naar de licentie. Plaatsnamen komen van [GeoNames](https://www.geonames.org/) (CC BY). Gratis dienst alleen niet-commercieel (geen abonnement of reclame), minder dan 10.000 aanvragen per dag. Bewaart logboeken met IP-adres en coördinaten hooguit 90 dagen |
| Agenda en herinneringen | macOS (EventKit) | Gebruiker geeft toestemming; gegevens blijven op de Mac |
| Hoes bij Spotify | Het openbare adres dat Spotify aan elke website geeft (`open.spotify.com/oembed`), en anders het adres dat de Spotify-app zelf aan macOS geeft (`artwork url`); het plaatje komt van `scdn.co` of `spotifycdn.com` | De hoes is van de artiest of het label. Widiko toont hem alleen bij het nummer dat speelt, bewaart hem niet en levert er geen mee. Geen sleutel of account, dus de Web API van Spotify wordt niet gebruikt |
| Maanstand, aftellen, systeem | Zelf berekend of gelezen van de Mac | Geen |
| Spreuken | Traditionele spreekwoorden | Van niemand |
| Symbolen | SF Symbols van Apple | Alleen in apps voor Apple-apparaten, niet in een logo of app-icoon ([Xcode and Apple SDKs Agreement](https://www.apple.com/legal/sla/docs/xcode.pdf), artikel 2.10). Het app-icoon van Widiko is zelf getekend |
| Iconen op appknoppen | De apps op de Mac zelf | Widiko levert er geen mee, het toont alleen wat er al staat |
| Foto op de schermafbeelding `venster.png` | [Sunrise at Swiftcurrent Lake](https://commons.wikimedia.org/wiki/File:Sunrise_at_Swiftcurrent_Lake_%2826145798446%29.webm), Glacier National Park (NPS) | Publiek domein. De parkdienst heeft niets met Widiko te maken |
| Lettertypen | Die op de Mac staan | Die levert Widiko niet mee |
| Meegeleverde lettertypen (`Resources/Fonts`) | [Google Fonts](https://github.com/google/fonts): Pixelify Sans (Stefie Justprince), VT323 (Peter Hull), Playfair Display (Claus Eggers Sørensen), Bebas Neue (Dharma Type), Caveat (Pablo Impallari), Orbitron (Matt McInerney) | SIL Open Font License 1.1: gratis meeleveren mag, met de licentie erbij (staat naast elk bestand, ook in de app). Ongewijzigd. Niet los verkopen, en een aangepaste versie mag niet dezelfde naam houden |

De naam Open-Meteo.com staat op de kant-en-klare weerwidgets en een klik op zo'n widget opent de site. Alle links staan ook bij de instellingen van het weer.
Widiko rondt de getallen af; dat is de enige bewerking.

**Wordt Widiko betaald, of komt er reclame in?** Dan eerst een betaald Open-Meteo-abonnement nemen of overstappen,
bijvoorbeeld naar [MET Norway](https://api.met.no/doc/TermsOfService) (commercieel toegestaan, wel contactgegevens in elke aanvraag nodig).

## Bekeken, niet gebruikt

- [Übersicht](https://github.com/felixhageloh/uebersicht) (GPL-3.0): de galerij en veel widgets hebben geen licentie, en het is webcode die niet in Widiko draait.
- [Nager.Date](https://nagerholidays.com/legal/termsofservice) (feestdagen): gratis alleen voor privé en non-profit.
- [Frankfurter](https://frankfurter.dev/) (wisselkoersen): vrij te gebruiken, kan later een widget worden.
