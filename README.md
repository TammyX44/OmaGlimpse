<h1 align="center">OmaGlimpse</h1>

<p align="center">
  Floating, theme-aware desktop cards for <a href="https://omarchy.org">Omarchy</a>:<br>
  system stats, battery, media, processes, disks, network and temperatures at a glance.
</p>

<p align="center">
  <img alt="Version 3.3.1" src="https://img.shields.io/badge/version-3.3.1-blue">
  <img alt="MIT license" src="https://img.shields.io/badge/license-MIT-green">
  <img alt="Omarchy plugin" src="https://img.shields.io/badge/Omarchy-plugin-orange">
  <img alt="Quickshell and QML" src="https://img.shields.io/badge/Quickshell-QML-lightgrey">
</p>

<p align="center">
  <img src="preview.png" alt="OmaGlimpse: theme-aware desktop widgets for Omarchy" width="900">
</p>

<p align="center"><em>System Monitor, Media, Battery and Temperature in the Japan Night community theme. The media card is playing an original demo audio sample.</em></p>

## Highlights

- **Follows your Omarchy theme.** Colors update with the theme, or switch on custom colors, opacity and blur in settings.
- **Seven cards.** System monitor, battery and power, media, top processes, network, disks and temperatures. Four are on by default.
- **Multi-GPU aware.** One GPU gauge cycles through every detected GPU by scroll, drag, arrow keys or hover arrows. Intel, NVIDIA and AMD readings are supported.
- **Monitor-aware layouts.** Each monitor setup remembers its own layout. Save named layouts such as Work or Gaming.
- **Sizes that adapt.** Width and height sliders each have an **Auto** reset. Short cards switch to compact layouts instead of stretching.
- **Light on resources.** Collectors pause while the session is locked, the display is off or the overlay is hidden, and slow down in power-saver mode.
- **Safe by design.** Remote album art is size-limited and sanitized, and settings paste is bounded and never watches the clipboard. The plugin installs no packages and asks for no elevated privileges.

## The cards

| Card | Shows | Options in settings |
| --- | --- | --- |
| **System Monitor** | CPU and memory gauges, each with a one-minute trend line underneath, plus one GPU gauge that switches between detected GPUs. | Show or hide each gauge, trend lines on or off, choose the GPU, name each detected GPU, gauge size, update interval. |
| **Battery & Power** | Charge and battery energy flow (UPower), plus power-profile buttons when the system supports them. | Show power (W), show power profiles, gauge size. |
| **Media Player** | Track details, album art, timeline and playback controls for an MPRIS player. | Show album art, show playback controls. |
| **Top Processes** | Processes ranked by recent CPU or memory use. | Process count, sort by CPU or memory, update interval. |
| **Network Speed** | Live download and upload rates and a short traffic history. Off by default. | Interface (automatic or chosen), gauge scale (automatic or fixed MB/s), history graph on or off. |
| **Disk Usage** | Usage of mounted filesystems; pseudo-filesystems are filtered out. Off by default. | Update interval. |
| **Temperature** | CPU and GPU sensors and fan speed where available, with a one-minute trend of the hottest sensor. Off by default. | CPU, GPU and fan toggles, trend line on or off, Celsius or Fahrenheit. |

Every card can also be moved, resized, given an opacity and, optionally, set to **click-through** so it ignores mouse input.

## Screenshots

<table>
  <tr>
    <td align="center"><img src="assets/omaglimpse-desktop.png" alt="A minimal four-card OmaGlimpse layout in the Japan Night community theme" width="440"><br><sub>Japan Night (dark)</sub></td>
    <td align="center"><img src="assets/omaglimpse-light.png" alt="Network, disk, process and temperature cards in Omarchy's Catppuccin Latte theme" width="440"><br><sub>Catppuccin Latte (light)</sub></td>
  </tr>
</table>

<p align="center"><sub>Wallpapers in these screenshots are original artwork made for this repo (<code>assets/wallpapers/</code>).</sub></p>

<p align="center">
  <img src="assets/omaglimpse-vs-btop.png" alt="OmaGlimpse beside btop on an Omarchy desktop" width="900"><br>
  <em>OmaGlimpse and btop side by side for a visual comparison. This is not a performance benchmark.</em>
</p>

<p align="center">
  <img src="assets/gpu-live-preview.gif" alt="GPU switching with live Intel and NVIDIA readings" width="520"><br>
  <em>Five seconds of live desktop readings at normal speed. <a href="assets/gpu-live-preview.mp4">Watch the video</a> or the <a href="assets/omaglimpse-promo.mp4">full demo</a>.</em>
</p>

## Requirements

- Omarchy with the Quickshell-based `omarchy-shell` and its plugin commands.
- Standard Linux `/proc` and `/sys` interfaces, Python 3 for process snapshots, and `df`, `timeout` and a POSIX shell for disk and sensor readings.

Optional, for specific features:

| Feature | Needs |
| --- | --- |
| Battery status and energy flow | UPower |
| Media controls | An MPRIS-capable player |
| NVIDIA readings | `nvidia-smi` |
| Intel GPU usage | `intel_gpu_top` from `intel-gpu-tools` (a version with CSV output, `-c`), with performance counters readable by your user |
| AMD GPU usage, VRAM, temperature | Readable `/sys` interfaces exposed by the driver |
| Better GPU names | `lspci` |
| Remote album covers | curl 8.4+ for size- and time-limited HTTPS downloads. Local covers and the theme-matched fallback work without it. |
| Paste in settings | `wl-clipboard`. Typing works without it. |
| Power profiles | `powerprofilesctl` and a supported driver. The buttons call Omarchy's `omarchy-powerprofiles-set`. |

Unavailable readings are hidden or shown as unavailable, and detected GPUs stay selectable when readings are missing or the device is sleeping.

## Install

```bash
omarchy plugin add https://github.com/TammyX44/OmaGlimpse.git --enable
```

The plugin adds a settings button to the Omarchy bar (right section by default). If you installed an earlier development build, remove or disable it first to avoid duplicate cards. Your saved settings live in a separate JSON file and are not overwritten.

### Update

```bash
omarchy plugin update io.github.tammyx44.omaglimpse
```

If the shell still shows the previous widget afterwards, run `omarchy restart shell`.

### Uninstall

Run `omarchy plugin remove` and select `io.github.tammyx44.omaglimpse` from the list. Omarchy disables the plugin and removes its folder. Your preferences in `~/.config/omarchy/tammy-widgets.json` are left in place; delete that file yourself if you no longer want them.

## Configuration

Click the OmaGlimpse button in the bar, or right-click any card and choose **Open full settings**. The panel lets you enable cards, set appearance and sizes, pick a position preset (left, right, top, bottom, center or spread), and enter edit mode to drag cards.

**Config file.** Settings are saved to `~/.config/omarchy/tammy-widgets.json`. The filename is kept from the earlier OmaWidgets name so existing preferences carry over. The file is created on first save, the plugin reloads it when it changes, and you can edit it by hand. If it contains invalid JSON, fix it or use **Reset to defaults** in the panel, which asks for confirmation. Writes are atomic and debounced, but unsaved changes are not guaranteed to survive a power failure or a forced kill.

<details>
<summary><strong>Layout editor and monitor setups</strong></summary>

&nbsp;

Turn on edit mode to see alignment guides while dragging. Grid snapping and card-edge snapping are configured separately under **Layout Editor**, and guides use **Card Spacing** for consistent gaps. **Undo last layout change** restores positions, sizes, enabled cards and spacing. Theme and data-source preferences are left alone.

Save a named arrangement such as Work or Gaming and load it later. Replacing or deleting a named layout needs a second click.

**Widget display** chooses the monitor that holds the cards. Each monitor arrangement, resolution and scale remembers its own layout, and reconnecting a known setup restores it. A smaller setup fits manual positions to its usable area without changing what was saved for the larger one. Cards that cannot fit still raise a layout warning. The cards occupy one display at a time.

</details>

<details>
<summary><strong>Card sizing: Auto vs manual</strong></summary>

&nbsp;

Each card's expanded settings have independent **Card Width** and **Card Height** sliders, each with an **Auto** reset. Height defaults to Auto, so existing layouts are unchanged.

In edit mode you can also drag a card's edges and corners to resize it, to any size you like: from 120 x 56 px to the usable screen area, on any monitor size or aspect ratio. Dragging is never blocked: a card can grow over its neighbours, and the card you resized is brought to the front. A badge shows the size as you drag. Sizes snap to a 10 px step and to nearby cards' widths and heights as a soft assist; hold **Alt** to turn snapping off for exact sizes. Snapping is sticky (a step only changes 3 px past its midpoint), so a hand resting on a boundary never makes the card flicker. Double-click an edge or corner to return that side to Auto. Each resize is one undo step, and what you see while dragging is exactly what is saved. Grab areas never cover more than a third of a side, so even the smallest card can still be moved.

### How cards respond to size

A card is exactly the size you give it, and it fills that size: there is no fixed minimum height per card, no clipped or overlapping text, and no half-shown rows. Two mechanisms work together:

- **Layout tiers.** Inside its box each card picks, from the box alone, the arrangement that shows the most at a readable size, so the look you preview while dragging is the look you get after a restart:
  - **System Monitor, Network Speed:** rings in the rows and columns that give the largest ring, with labels under them (compact labels on short cards), labels beside them on wide strips, or plain `CPU 34%` lines when no ring would be readable. Labels grow with large rings, trend graphs take spare room without costing ring size, and a ring never shrinks while you make the card bigger.
  - **Battery:** ring over label, status and profile buttons; ring beside them; or one line on short strips. Profile buttons stay unless dropping them buys a much bigger ring.
  - **Temperature:** reading, status and sensors scale together, side by side, stacked, or in one line on strips; the trend takes the height left over.
  - **Top Processes, Disk Usage:** the heading, column labels and note appear by priority, the list shows whole rows only (scrolling settles on a row), and spare height spaces the rows out. A tall Top Processes card shows more processes than the configured count (up to 15).
  - **Media:** a one-row strip under 100 px (play/pause stays even on the narrowest strip), the classic row, or the artwork on top in tall cards.
- **Content scale.** Once a card is larger than its Auto size in both directions, its layout is drawn larger, continuously, so a big card shows big, crisp text, rings and graphs instead of a small layout in the middle. Corner radius and border keep the theme's size, and graphs and artwork are rendered at the larger size so nothing looks blurry.

Auto sizes, and cards with only a width set, keep their classic look (rings grow with extra width, as before).

## Development

CI runs the Node tests, validates `manifest.json` and runs the Python tests. `sh tests/run-all.sh` runs everything below plus a strict resize sweep. The full local set:

```bash
node --test tests/*.test.cjs
python3 -m unittest discover -s tests -p 'test_*.py' -v
sh tests/run-gpu-qml-tests.sh
sh tests/sampling-run-qml-tests.sh
NETWORK_QML_TESTS=1 node --test tests/network-history.test.cjs
sh tests/run-layout-qml-tests.sh
sh tests/run-persistence-qml-tests.sh
sh tests/run-safe-textfield-qml-tests.sh
sh tests/run-sizing-qml-tests.sh
LIST_CARD_QML_TESTS=1 node --test tests/list-card-resizing.test.cjs
node --test tests/media-resizing.test.cjs
GAUGE_QML_TESTS=1 node --test tests/gauge-breakpoints.test.cjs
RING_QML_TESTS=1 node --test tests/ring-scaling.test.cjs
HISTORY_QML_TESTS=1 node --test tests/history-graphs.test.cjs
sh tests/run-resize-sweep.sh --strict   # every card at a grid of sizes; SWEEP_OUT=dir saves PNGs
```

The QML checks need an installed Omarchy shell, Quickshell and QtTest. Set `OMARCHY_SHELL_DIR` if the shell is not at `/usr/share/omarchy/shell`. They use temporary settings and simulated Intel, NVIDIA and AMD telemetry, and they leave your desktop settings untouched.

> **The layout and persistence suites need a running Wayland session.** They load the real desktop types, open a temporary window and use an isolated settings file. The other QML suites run offscreen. Python collector runtime checks skip on systems without the required QML modules.

<details>
<summary><strong>Benchmark note</strong></summary>

&nbsp;

`node tests/benchmark-collectors.cjs` runs a short before/after collector workload check. It compares the working tree with `HEAD` by default (set `BENCH_BASE_REF` to compare against an earlier revision after committing). It runs all seven cards offscreen with simulated normal, saver and paused states, and reports CPU, main-process PSS and voluntary context switches. It changes no desktop preferences or power state.

The [local 3.2.0 results](tests/benchmark-results-2026-10-10.json) show lower CPU in the simulated paused state (8.2% to 2.2% of one core), similar memory and fewer voluntary context switches. Normal active CPU rose (10.28% to 13.0%) with the added functionality. Context switches are not kernel wakeup counts, and this short software-rendered run is not a whole-desktop or energy benchmark. It does not establish an overall CPU reduction or native desktop energy savings.

</details>

## Roadmap

Planned ideas include workspace-aware card visibility and further visual polish. These are proposals, not commitments or dates.

## Credits

Created by [TammyX44](https://github.com/TammyX44). Thanks to [peterxiemin](https://github.com/peterxiemin) for fixing the media card overlap when playback starts ([PR #1](https://github.com/TammyX44/OmaGlimpse/pull/1)).

## License

MIT. See [LICENSE](LICENSE).
