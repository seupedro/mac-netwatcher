# Mac Netwatcher

**English** · [Português](README.pt-BR.md)

A tiny macOS menu bar app that shows whether your internet is working right
now, and keeps a record of every time it dropped.

<p align="center">
  <img src="docs/en/panel-dark.png" width="440" alt="Mac Netwatcher panel, dark mode">
  <img src="docs/en/panel-light.png" width="440" alt="Mac Netwatcher panel, light mode">
</p>

## What it does

- **Menu bar:** a colored dot and the current latency (for example `● 14 ms`).
  Green, yellow, orange and red by default; you choose the limits and colors,
  and what to show: both, only the dot, only the number (with or without
  color) or a speedometer. Hover over it to see the latency in any style.
- **Click it** for a panel with:
  - a latency chart (1 min to 24 h);
  - a strip of the last 24 hours;
  - uptime, outages, median and p95 latency;
  - the most recent outages.
- **Keeps a log** of every test and every outage in `~/.netwatch`, so you can
  see (or prove) exactly when and for how long your connection was down.
- **Works where ping doesn't.** It tests with a TCP connection to port 443
  instead of ICMP, so it works on networks that block ping, like many mobile
  carriers.
- **Counts an outage only when everything fails.** If 1.1.1.1 doesn't answer,
  it tries 8.8.8.8 and 9.9.9.9 before reporting one.
- **Knows when the Mac is asleep.** It pauses during sleep (including the
  short maintenance wakes with the lid closed), so sleep never shows up as an
  outage.
- **English and Portuguese.** It follows the macOS language, or you pick one
  in Settings.

## Built for low memory and battery use

It's meant to run all day without you noticing. Measured on a MacBook with
Apple silicon (macOS 15), menu closed:

| | |
|---|---|
| Memory (physical footprint) | **~12 MB**, with 24 h of history loaded |
| Energy Impact (Activity Monitor) | **~0.2** |
| CPU | **~0.2 %** (about two and a half seconds of CPU every 20 minutes) |
| Wakeups | **~0.7 per second** |
| App size | 710 KB (universal binary) |

How it gets there:

- **One small test every 2 seconds.** It does a single TCP handshake to a
  single server and closes it with a reset, so there's no FIN exchange and no
  socket left in TIME_WAIT. The backup servers are only tried when the first
  one fails.
- **No threads waiting around.** A system timer with 10 % leeway lets macOS
  group the wakeup with other work. The test runs at "utility" priority, so it
  can stay on the efficiency cores.
- **Wakes the interface only when needed.** The menu bar follows every test
  (every 2 s), but is redrawn only when the number or the color changes, and
  not at all while the screen is off. The panel is drawn only while the menu
  is open.
- **Compact history.** 8 bytes per sample. Samples go to disk in batches every
  30 s; outages are written immediately.
- **Native and dependency-free.** Plain AppKit, drawn by hand: no WebView, no
  Electron, no third-party libraries. The translations are plain strings in
  the code, with no localization bundles to load.
- **Careful with the color picker.** It opens on the RGB sliders, because
  showing the color wheel alone pushes the app to about 70 MB. The Settings
  window is released as soon as you close it.

Opening the menu can briefly use more memory, because macOS sets up graphics
buffers for it: up to about 90 MB for a moment in dark mode. It settles back
to roughly 15–23 MB.

## Install

Requires macOS 14 or later (Apple silicon or Intel).

### With Homebrew

```sh
brew install --cask seupedro/tap/mac-netwatcher
```

The cask removes the quarantine flag, so it opens without the Gatekeeper
warning. To start it at login: **System Settings → General → Login Items**.
`brew uninstall --cask mac-netwatcher` removes it (`--zap` also deletes the
data in `~/.netwatch`).

### Manually

1. Download the `mac-netwatcher-*.zip` file from the
   [latest release](https://github.com/seupedro/mac-netwatcher/releases/latest),
   unzip it and move `Mac Netwatcher.app` to `/Applications`.
2. The app isn't notarized by Apple. The first time you open it, macOS will
   block it: go to **System Settings → Privacy & Security** and click
   **Open Anyway**. Or run:
   ```sh
   xattr -dr com.apple.quarantine "/Applications/Mac Netwatcher.app"
   ```
3. To start it at login: **System Settings → General → Login Items** and add
   Mac Netwatcher.

### From source

Needs the Xcode Command Line Tools (`xcode-select --install`).

```sh
git clone https://github.com/seupedro/mac-netwatcher
cd mac-netwatcher
scripts/instalar.sh   # builds, installs to /Applications and starts at login
```

`scripts/instalar.sh --remover` uninstalls it. The app and its LaunchAgent go
to the Trash; your data stays in `~/.netwatch`.

## Settings

Open the menu → **Settings…** (⌘,). The window has four tabs.

**Colors:** the latency color bands. You can have as many as you want.

<p align="center"><img src="docs/en/settings-colors.png" width="430" alt="Settings, Colors tab"></p>

**Menu Bar:** dot and number, dot only, number only (with or without color) or
a green, yellow and red speedometer. It applies right away. With no internet,
the dot and the speedometer turn red with an X, and the number becomes
"offline" in red.

The speedometer uses three of your bands' colors: the first, the second and
the last. Bands in between use the second one, so orange shows as yellow by
default. The needle rises with latency: green at the start of the arc, yellow
around the middle, red at the end.

<p align="center"><img src="docs/en/settings-menubar.png" width="430" alt="Settings, Menu Bar tab"></p>

**Language:** English, Portuguese, or Automatic (follows the macOS language).
It applies right away, without restarting.

<p align="center"><img src="docs/en/settings-language.png" width="430" alt="Settings, Language tab"></p>

**About:** version, license and a link to this page.

<p align="center"><img src="docs/en/settings-about.png" width="430" alt="Settings, About tab"></p>

Everything is saved in `~/.netwatch/config.toml`, which you can also edit by
hand (then open the menu again to apply):

```toml
idioma = "en"  # "en" or "pt"; remove the line to follow macOS
# menu bar: "bolinha" (dot only), "numero" (number only, in color),
# "numero_sem_cor" (number only, no color) or "velocimetro" (speedometer);
# remove the line to show the dot and the number
barra = "bolinha"

faixas = [
  { ate_ms = 100, cor = "#168038", cor_escuro = "#30d158" },  # up to 100 ms: green
  { ate_ms = 200, cor = "#967300", cor_escuro = "#ffd60a" },  # up to 200 ms: yellow
  { ate_ms = 300, cor = "#d25a00", cor_escuro = "#ff9f0a" },  # up to 300 ms: orange
  { cor = "#c82424", cor_escuro = "#ff6961" },                # above: red
]
```

`cor` is used in light mode and `cor_escuro` in dark mode.

## Files

| File | Contents |
|---|---|
| `~/.netwatch/samples.csv` | One line per test: time, epoch, latency in ms (empty = no answer), server |
| `~/.netwatch/events.log` | `DOWN`, `UP`, `PAUSE` (no measurements, e.g. sleep), `START` and `END` (`CAIU`, `VOLTOU`, `PAUSA`, `INICIO`, `FIM` in Portuguese) |
| `~/.netwatch/config.toml` | Language, menu bar style and color bands |
| `~/Library/Logs/Netwatch.log` | App log (when started by the LaunchAgent) |

## Development

```sh
scripts/compilar.sh   # "build/Mac Netwatcher.app" (universal)
scripts/testar.sh     # tests
scripts/capturas.sh   # the screenshots in docs/, from made-up data
```

For testing without touching your real data, run the binary with
`NETWATCH_DIR=/some/folder`. Add `NETWATCH_PNG=panel.png` to save the panel as
an image and quit; `NETWATCH_JANELA=0-5` picks the time window,
`NETWATCH_TEMA=claro|escuro` the theme and `NETWATCH_IDIOMA=en|pt` the
language. The code and its comments are in Portuguese.

## License

[MIT](LICENSE)
