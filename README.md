# Widiko

Desktop widgets for the Mac that you design yourself. No code, no subscription.

> **Beta.** Free, and still being built. Things can change or go wrong.

### [⬇︎ Download Widiko](https://github.com/catelixs/Widiko/releases/latest/download/Widiko.dmg)

macOS 13 or newer · Apple Silicon and Intel · free

<img src="docs/venster.png" width="640" alt="The Widiko window">

- **Let Widiko set it up**: say what you use your Mac for, and it puts together complete desktops on the calmest places of your wallpaper, also when that is a video
- A preview of your own desktop, where you put the widgets in place
- More than one screen? Each has its own widgets; copy a layout with one click, and unplugging a screen loses nothing
- Profiles, each a complete desktop with its own widgets, for work and for the weekend: change with one click, or by itself from and until the time and day you choose
- Share a widget or a whole desktop as a file, and open what others made
- 77 ready-made widgets: clocks, calendar and agenda, weather, countdowns, system meters and graphs, text and photos
- Widgets to click: buttons for apps, folders and websites, notes, focus timer, habits, wheel of choices, colour picker
- Music from Apple Music or Spotify: ten ready-made players, or build your own from loose parts, in the colours of the cover
- Files close at hand, and the texts you copied last
- For fun: a plant that grows with your habits, a pet that sleeps at night, and three in a row
- Photo albums that change at your pace, and GIFs: drop them on the preview
- Widgets can stand behind the mountains or the person on your wallpaper; choose yourself what stands in front with a brush, a click on an object or a magic wand
- Search them, or browse by category
- Seven styles with one click, and finer details when you want them
- Templates for every widget, and templates of your own; *Match wallpaper* takes the colours from your wallpaper, *Surprise me* tries something new
- Works together with [Velieko](https://github.com/catelixs/Velieko): change its clock like a widget, and let your widgets change colour with the wallpaper
- Change everything, within limits that keep it looking good, and put any setting back with one click: colours, fonts, sizes, shapes, glass, gradients, layers
- Themes that recolour all widgets at once
- Drag and drop, both in the editor and on the desktop
- Choose several widgets with Shift, and move, line up or restyle them together
- Save a step, try anything, and go back to it with one click
- A click on a widget opens the app that belongs to it, or your own app, file, website or shortcut
- Hold Option (⌥) above a widget on the desktop to move it, or to change it with the right mouse button
- Turn any widget: drag the round button at its corner, or type the degrees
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

- **Copied texts**: only while you have that widget, only in memory, and never saved. What password apps mark as secret is left out.
- **Music**: the song comes from the player on your own Mac. macOS asks for permission before the buttons work. The cover of a song in Spotify is looked up and loaded at Spotify itself (`open.spotify.com` and its picture servers), without a permission, an account or cookies, and only when the widget shows a cover; like every website it gets your IP address. Turn **Cover** off and nothing is loaded.
- **Shared files**: the texts and photos in the widgets go along. Your notes, habits and saved colours do not, and neither do buttons for your own files and shortcuts.

## Build

Needs macOS 13 or newer and the Command Line Tools (`xcode-select --install`); Xcode is not required.

```sh
Scripts/build-app.sh                              # makes .build/Widiko.app
swift build && .build/debug/Widiko --self-test    # runs the tests
```

Your widgets are kept in `~/Library/Application Support/Widiko`.

## Support

Widiko and the other apps are free and stay free. If you like them, you can [buy us a coffee on Ko-fi](https://ko-fi.com/catelixs).

## Credits and sources

Weather data by [Open-Meteo.com](https://open-meteo.com/) ([CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)), rounded for display. Place names by [GeoNames](https://www.geonames.org/) (CC BY 4.0).
The photo in the screenshot is [Sunrise at Swiftcurrent Lake](https://commons.wikimedia.org/wiki/File:Sunrise_at_Swiftcurrent_Lake_%2826145798446%29.webm) by Glacier National Park (NPS), public domain; the park service does not endorse Widiko.
All ready-made widgets are our own designs. Not affiliated with Apple. Sources and licences: [docs/BRONNEN.md](docs/BRONNEN.md) (Dutch).
