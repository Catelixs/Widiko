# Widiko

Desktop widgets for the Mac that you design yourself. No code, no subscription.

> **Beta.** Free, and still being built. Things can change or go wrong.

### [⬇︎ Download Widiko](https://github.com/catelixs/Widiko/releases/latest/download/Widiko.dmg)

macOS 13 or newer · Apple Silicon and Intel · free

<img src="docs/venster.png" width="640" alt="The Widiko window">

- **Let Widiko set it up**: say what you use your Mac for, and it puts together complete desktops on the calmest places of your wallpaper, also when that is a video
- A preview of your own desktop, where you put the widgets in place
- More than one screen? Each has its own widgets; copy a layout with one click, and unplugging a screen loses nothing
- 54 ready-made widgets: clocks, calendar and agenda, weather, countdowns, system meters, text and photos
- Widgets to click: buttons for apps, folders and websites, notes, focus timer, habits, wheel of choices, colour picker
- Photo albums that change at your pace, and GIFs: drop them on the preview
- Widgets can stand behind the mountains or the person on your wallpaper
- Search them, or browse by category
- Seven styles with one click, and finer details when you want them
- Templates for every widget, and templates of your own; *Find match* takes the colours from your wallpaper, *Surprise me* tries something new
- Works together with [Velieko](https://github.com/catelixs/Velieko): change its clock like a widget, and let your widgets change colour with the wallpaper
- Change everything, within limits that keep it looking good, and put any setting back with one click: colours, fonts, sizes, shapes, glass, gradients, layers
- Themes that recolour all widgets at once
- Drag and drop, both in the editor and on the desktop
- Nine themes for the window itself, the same as in [Velieko](https://github.com/catelixs/Velieko)
- English and Dutch

## Install

Needs macOS 13 or newer, on Apple Silicon or Intel.

1. [Download](https://github.com/catelixs/Widiko/releases/latest/download/Widiko.dmg) and open **Widiko.dmg**, and drag **Widiko** to **Applications**.
2. Open Widiko. macOS says it *could not verify* that Widiko is free of malware. Click **Done** (not *Move to Trash*).
3. Go to **System Settings → Privacy & Security**, scroll down and click **Open Anyway** next to Widiko. Confirm with your password or Touch ID.

You only do this once; updates from inside the app don't show the warning again.

**Why the warning?** Apple only trusts apps from developers who pay for a developer account and send every version to Apple to be checked. Widiko is a free hobby project without that account. All the source code is here, so anyone can check it or build the app themselves.

## More apps

Widiko is part of a family of small, free apps for your Mac. They share one style and work together.

**Try [Nuviko](https://github.com/catelixs/Nuviko)** (beta): it installs and updates all of them with one click, and after Nuviko itself you don't see the macOS warning again.

| App | What it does |
|---|---|
| [**Velieko**](https://github.com/catelixs/Velieko) | Bring your desktop to life: your own videos and photos, or calm, moving landscapes, with a clock. |
| [**Curviko**](https://github.com/catelixs/Curviko) | Make your cursor your own: custom cursors, trails, click effects and a little buddy. |
| **Ikooniko** | Coming soon: make your icons your own: other icons, folder colours and packs for your whole Mac. |
| **Dockiko** | Coming soon: make your Dock your own. |

## Privacy

No account, no ads, no tracking. Your widgets and photos stay on your Mac. Once a day Widiko asks GitHub for a new version; you can turn that off, and it only installs one when you click **Update now**. The weather comes from [Open-Meteo](https://open-meteo.com/en/terms), only while a weather widget is on: it gets a rounded location, or the name of the city you search for, and like every website your IP address. It keeps those logs for 90 days at most.

## Build

Needs macOS 13 or newer and the Command Line Tools (`xcode-select --install`); Xcode is not required.

```sh
Scripts/build-app.sh                              # makes .build/Widiko.app
.build/Widiko.app/Contents/MacOS/Widiko --self-test      # runs the tests
```

Your widgets are kept in `~/Library/Application Support/Widiko`.

## Credits and sources

Weather data by [Open-Meteo.com](https://open-meteo.com/) ([CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)), rounded for display. Place names by [GeoNames](https://www.geonames.org/) (CC BY 4.0).
The photo in the screenshot is [Sunrise at Swiftcurrent Lake](https://commons.wikimedia.org/wiki/File:Sunrise_at_Swiftcurrent_Lake_%2826145798446%29.webm) by Glacier National Park (NPS), public domain; the park service does not endorse Widiko.
All ready-made widgets are our own designs. Not affiliated with Apple. Sources and licences: [docs/BRONNEN.md](docs/BRONNEN.md) (Dutch).
