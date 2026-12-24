<h1 align="center">OmaGlimpse</h1>

<p align="center">
  Floating, theme-aware desktop cards for <a href="https://omarchy.org">Omarchy</a>:<br>
  system stats, battery, media, processes, disks, network and temperatures at a glance.
</p>

<p align="center">
  <img alt="Version 3.5.0" src="https://img.shields.io/badge/version-3.5.0-blue">
  <img alt="MIT license" src="https://img.shields.io/badge/license-MIT-green">
  <img alt="Omarchy plugin" src="https://img.shields.io/badge/Omarchy-plugin-orange">
  <img alt="Quickshell and QML" src="https://img.shields.io/badge/Quickshell-QML-lightgrey">
</p>

<p align="center">
  <img src="preview.png" alt="OmaGlimpse: theme-aware desktop widgets for Omarchy" width="900">
</p>

<p align="center"><em>System Monitor, Media, Battery and Temperature in the Japan Night community theme. The media card is playing an original demo audio sample.</em></p>

## Highlights

- **Follows your Omarchy theme.** Colors update with the theme, or switch on custom colors, opacity and card material in settings.
- **Seven cards.** System monitor, battery and power, media, top processes, network, disks and temperatures. Four are on by default.
- **Multi-GPU aware.** One GPU gauge cycles through every detected GPU by scroll, drag, arrow keys or hover arrows. Intel, NVIDIA and AMD readings are supported.
- **Monitor-aware layouts.** Each monitor setup remembers its own layout. Save named layouts such as Work or Gaming.
- **Sizes that adapt.** Width and height sliders each have an **Auto** reset, and in edit mode you can drag a card's edges and corners. Every card re-lays itself out to fill whatever size you give it, from 120 x 56 px up.
- **Per-workspace cards.** Show a card only on the workspaces you list, such as `1, 3-5`. Hidden cards stop sampling.
- **Warns when a reading stays high.** A small status dot and subtle tint turn amber, then red, when a card's main reading stays high for a few seconds.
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

## Card style

Cards have three global material styles in settings:

- **Flat** — the classic translucent card surface.
- **Frosted** — the default. Hyprland blurs what is behind each rounded card, and the plugin adds a restrained theme-coloured tint, top highlight and 1 px inner edge.
- **Liquid** — adds refraction over supported still wallpapers, with a clearer tint and stronger edge light. A static inner contour replaces the refraction when wallpaper sampling is unavailable, including for wallpapers over 32 MB, over 48 megapixels or wider or taller than 16384 px, which are never decoded.

**Material strength** runs from clear glass (0) to a heavy frost (100). On a still wallpaper the card blurs that image itself, up to about 48 px, and deepens the tint, edge and shadow. Hyprland's `decoration.blur` settings still apply underneath and are not changed by the slider. A video wallpaper is not sampled, so the slider only changes tint, edge and shadow there. Quickshell cannot report whether the compositor accepted the blur request, so Frosted and Liquid keep enough tint to remain readable even when compositor blur is unavailable; there are no animated effects to disable for reduced motion. Older `blurEnabled` / `blurIntensity` settings migrate automatically to Flat/Frosted and Material strength.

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

- Omarchy 4.5 or newer, with the Quickshell-based `omarchy-shell` and its plugin commands.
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

**Christmas decorations.** From 1 December to 6 January every card wears a snowy garland with its own ornament: baubles, letters to Santa, a gold star, stockings, candy canes, presents, or a bow with bells. The media card shows a winter scene while nothing is playing. Set **Christmas** to **On** to keep them all year or **Off** to hide them. The decorations sit behind the readings, take no clicks and are still pictures, so they do not animate in the background.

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

</details>

<details>
<summary><strong>Show on workspaces</strong></summary>

&nbsp;

Each card's expanded settings have a **Workspaces** field. Type workspace numbers and ranges such as `1, 3-5` (numbers 1 to 99, in any order, separated by commas or spaces) and the card shows only on those Hyprland workspaces; it fades out when you leave them and back in when you return. Press Enter or leave the field to save. Text that is not understood is not saved: the field names what it could not read and keeps the last good rule. **All** (or an empty field) shows the card everywhere, which is also what older config files without the setting do.

- A card never vanishes because the workspace is unknown: with no workspace information, or on a special workspace such as the scratchpad, every card shows. A card ruled to `6` stays hidden on workspace 100, which a rule cannot list.
- A card hidden by its rule stops its own sampling. A collector shared between cards (such as the GPU collector used by System Monitor and Temperature) keeps running while any card that needs it is visible. A card shown again starts from fresh readings and, for the sustained-reading warning, from calm.
- Cards hidden by a rule do not block or snap a card you are dragging. Edit mode still follows the rule, so a card ruled to other workspaces is not shown while you edit here.
- The rule is saved per card as a list of numbers (`"workspaces": [1, 3, 4, 5]`).

</details>

<details>
<summary><strong>Sustained high-reading warning</strong></summary>

&nbsp;

When a card's main reading stays high, a subtle tint across the card and one 6 px status dot in the top-right corner turn amber, and red if it gets worse. There is no outline or glow. The tint is drawn above the card surface but below the content, so it does not dim readings, and the indicator works at every card size, with trends, in edit mode and with workspace rules. Colours come from your theme (its warning and urgent colours), and red has a slightly stronger tint so the two levels differ without relying on colour alone. Fades follow the shell's reduced-motion setting; with reduced motion the static dot is the state indicator.

| Card | Reading | Amber at | Red at | Amber / red settle back at |
| --- | --- | --- | --- | --- |
| System Monitor | CPU | 85% | 95% | 80% / 90% |
| System Monitor | Memory | 90% | 96% | 88% / 94% |
| Temperature | Hottest enabled sensor (always compared in Celsius) | 78 °C | 85 °C (the card's "Critical") | 75 °C / 82 °C |
| Disk Usage | Fullest filesystem | 90% | 97% | 89% / 96% |
| Battery & Power | Charge, only while discharging | 20% or lower | 10% or lower | 22% / 12% or higher |

Amber and red are at or above the value shown (CPU, memory, temperature, disk), settling back at or below the last column; the battery is the other way round. A level appears only after the reading has stayed past its threshold for **5 seconds**, so a brief spike stays quiet, and leaves only after it has stayed back past the threshold by the margin shown for **3 seconds**, so a reading hovering on a line does not flicker. System Monitor shows the worse of CPU and memory. A reading that is unavailable (a dash on the card) is not counted as low or high: it never starts a warning, and a warning that is showing settles back after 3 seconds without a reading, for example when the battery goes on the charger. A card hidden by a workspace rule or paused with the overlay starts calm when it comes back.

It is on by default. Turn it off for every card under the global **Warn on sustained high readings** setting, or for one card in that card's settings. The settings are saved as `global.readingAlerts` and `widgets.<card>.readingAlert`, and older files without them have the warning on. The logic lives in `lib/ReadingAlert.js` and has unit tests; the tint and dot are drawn by `components/AlertRim.qml`.

</details>

<details>
<summary><strong>Sampling and power behavior</strong></summary>

&nbsp;

All card collectors pause while the session is locked, the selected display is powered off, the overlay is hidden, or a card is hidden by its workspace rule. In power-saver mode, sampling intervals become three times longer, with an immediate refresh on resume. UPower and MPRIS keep their normal event-driven updates. Lock and display monitoring respond to logind and Hyprland events, with bounded fallback checks that retain the last known state if a check fails.

- **Top Processes** measures changes in process CPU ticks between snapshots. 100% is one fully busy logical CPU, so multithreaded processes can exceed 100%. A first sample or a reused PID shows a dash until there is a valid baseline. Memory is available immediately.
- **Power profiles** update promptly from service notifications. Hardware confirmation still follows a requested change, and a ten-second firmware check (thirty seconds in saver mode) catches hotkeys that bypass the service. Pending and failed requests are shown.
- **Network Speed** uses **Automatic** scaling, which rises promptly and falls gradually, or a fixed **MB/s** reference. Pauses, interface changes and counter resets rebaseline the rate instead of producing a false spike.

</details>

<details>
<summary><strong>Multiple GPUs</strong></summary>

&nbsp;

Scroll over the GPU gauge, drag horizontally, or use the arrows that appear on hover. With the gauge focused, the arrow keys work too. The gauge and labels slide together so the card size stays fixed, and fast scrolling keeps one pending step instead of restarting the transition. Scrolling and dragging are disabled in edit mode and when the card is click-through.

Default titles are **Integrated GPU** and **Discrete GPU** when the model is recognizable, with the hardware name underneath. Uncertain devices get a vendor title such as **Intel GPU** or **AMD GPU**. Under **System Monitor** settings you can choose the selected GPU and give each device a custom name. Clearing a name restores the default. Selection and names are saved by PCI identity, not by a changing DRM card number, and if the selected GPU disappears the first available device is shown until it returns.

The Temperature card uses the selected GPU's temperature. Both cards share one GPU collector at the shortest refresh interval their enabled readings need. Hardware discovery runs every 30 seconds. AMD sensors use direct file reads, NVIDIA queries are bounded and back off after failure, and Intel's optional tool streams samples. A sleeping GPU shows "Sleeping", and missing usage shows "Unavailable" with a dash instead of a false 0%.

Intel usage needs both `intel_gpu_top` and permission to read hardware performance counters. If the tool reports "Permission denied", installing it is not enough. See the [Linux performance-counter access documentation](https://www.kernel.org/doc/html/latest/admin-guide/perf-security.html) for `CAP_PERFMON` setup. OmaGlimpse runs the collector as your normal user and never changes permissions.

On first launch with older saved settings, the plugin clears space below the taller GPU card. Only manually positioned cards that are affected move down (horizontal positions stay), already-clear layouts stay put, and if there is not enough room the cards stay in place and the overlap warning remains available. This runs once.

</details>

<details>
<summary><strong>Media card details</strong></summary>

&nbsp;

The media card works with apps that expose MPRIS, including supported browsers and audio and video players. It reserves its playback height while idle, so starting a player never expands it over neighboring cards. If an older saved layout already overlaps, reposition the cards or apply a position preset once.

The timeline keeps its place even when a player omits timing data: unavailable times show `--:--`, and seeking is disabled until both duration and position are valid. Playback controls stay available for playing or paused sources without track metadata, subject to the player's capabilities and the **Show playback controls** setting. Switching players or tracks cancels an unfinished seek.

The repeat button cycles **Off, Playlist, Track** for the displayed player and is disabled when the player does not support repeat control. Progress reads fresh position and duration every two seconds while visible, with rate-aware interpolation in between. This catches same-track repeats and late duration changes even when a player sends no change signals. Reads use Python 3 and systemd's `busctl`. A percentage seek bar needs a real duration. Some BloomeeTunes Linux builds publish a stale position and omit `mpris:length`, so their MPRIS integration must be fixed before external widgets can seek reliably.

Remote HTTPS artwork is bounded and sanitized before Qt reads it. Only validated static PNG data is published, with compressed text, color profiles, EXIF and animation chunks stripped. Other remote image formats show the placeholder, and local artwork files still work. This addresses the PNG metadata expansion finding in [marketplace issue #11152](https://github.com/omacom/omarchy-plugin-marketplace/issues/11152). Publishing still requires validation of the final exact commit.

</details>

<details>
<summary><strong>Settings clipboard handling</strong></summary>

&nbsp;

The settings window exists only while open. Its native text renderers stay read-only even during keyboard editing, which stops Qt's automatic clipboard-availability handler from reading foreign clipboard offers. Explicit **Ctrl+V** or **Shift+Insert** runs an asynchronous helper with a 16 KiB input cap and one shared two-second deadline for MIME discovery and content. Oversized, slow, non-text and invalid UTF-8 offers are rejected, and closing or leaving the field cancels the request. No clipboard watcher runs in the background.

Fields keep cursor navigation, mouse selection, select-all, copy and cut, and bounded undo and redo. Direct key text and UTF-8 paste work. Native IME and preedit composition are not available through the read-only renderer. Paste errors are exposed through the field's accessibility description.

</details>

## Shell commands (IPC)

OmaGlimpse registers an IPC target named `io.github.tammyx44.omaglimpse`, so you can drive it from keybindings or scripts:

```bash
omarchy-shell io.github.tammyx44.omaglimpse openSettings
```

| Function | What it does |
| --- | --- |
| `openSettings` | Open the settings panel. |
| `openWidgetSettings <widgetId>` | Open settings focused on one card: `systemMonitor`, `battery`, `media`, `topProcesses`, `networkSpeed`, `diskUsage` or `temperature`. |
| `closeSettings` | Close the settings panel. |
| `toggleEdit` | Toggle layout edit mode. |
| `preset <name>` | Apply a position preset: `left`, `right`, `top`, `bottom`, `center` or `spread`. |
| `undo` | Undo the last layout change. |
| `rescan` | Reload the config file. |
| `status` | Print card positions, config and save state, GPU discovery and media state as JSON. |

`omarchy-shell` finds the running shell from `$OMARCHY_PATH`, so it also works with a custom or dev-linked Omarchy checkout. `qs ipc --path "$OMARCHY_PATH/shell" call io.github.tammyx44.omaglimpse <function>` still works too.

## Project structure

```text
manifest.json         Omarchy plugin manifest (id, version, entry points)
Widgets.qml           Desktop overlay: layout, settings, config persistence, IPC
SettingsButton.qml    Bar button that opens settings
widgets/              The seven cards plus GPU and artwork parts
components/           Shared UI: gauges, toggles, dropdowns, context menu,
                      safe text field, sampling policy, resize handles,
                      alert rim, workspace tracker
settings/             Settings panel, layout editor, size and workspace controls
lib/                  Pure JavaScript: config, models, theme, design tokens,
                      sizing and resize geometry, card size tiers, layout
                      profiles, workspace rules, reading alerts, sampling,
                      GPU, network history
scripts/              Helper processes: process and media snapshots, album art
                      fetching, bounded clipboard paste, GPU discovery
tests/                Node, Python and QML checks, plus the collector benchmark
assets/, preview.png  Screenshots, GPU preview and demo video
docs/                 Project notes, such as the widget audit
```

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

Planned ideas include further visual polish. These are proposals, not commitments or dates.

## Credits

Created by [TammyX44](https://github.com/TammyX44). Thanks to [peterxiemin](https://github.com/peterxiemin) for fixing the media card overlap when playback starts ([PR #1](https://github.com/TammyX44/OmaGlimpse/pull/1)).

## License

MIT. See [LICENSE](LICENSE).
