# RNC · Remote Node Configuration

RNC is a Flutter app for discovering and configuring lighting and timecode devices on a local network. It works with [Arjan van Vught’s rpidmx512 firmware](https://github.com/vanvught/rpidmx512) for Orange Pi Zero (Allwinner H3) and GigaDevice GD32 boards. You can manage legacy and newer nodes side by side.

![RNC on Linux showing the node list, HUB75 brightness, gamma and RGB gains, and the grey ramp preview](docs/screenshots/panel-output.png)

*Linux desktop screenshots use sample nodes. The connector pictures represent device functions. The available controls come from each node’s firmware.*

[Build on Linux](#build-on-linux) · [Find a node](#find-a-node) · [Match two panels](#match-two-panels) · [Edit LTC display colours](#edit-ltc-display-colours) · [Firmware compatibility](#firmware-compatibility)

## Build on Linux

The Linux x64 build has been tested on Ubuntu 24.04 with Flutter 3.50.3 and Dart 3.14.3. [Install Flutter](https://docs.flutter.dev/get-started/install) and make sure CMake, Ninja, pkg-config and the C++ development libraries are installed. From the repository root, run the following commands. The Ubuntu setup script installs Clang and the GTK 3 development headers.

```sh
sudo ./scripts/install-linux-deps.sh
flutter pub get
./run.sh
```

The launcher builds a release on first use. After changing source files, run `./run.sh --build`. To copy the app to another Linux x64 machine, take the entire `build/linux/x64/release/bundle/` directory, including `data/` and `lib/`.

For earlier alpha builds, see [project tags](https://github.com/hippyau/rnc/tags). Features vary by version. For other Flutter targets, run `flutter doctor` to check the platform toolchain.

## Find a node

1. Connect the computer and node to the same LAN over Ethernet or Wi-Fi. Enable HTTP configuration on the device if its firmware makes that optional.
2. Open RNC and select a node in the sidebar. Choose **Scan again** to refresh the list. If discovery misses a device, choose **Add by IP** and enter its IPv4 address.
3. Choose a section. On narrow screens, tap the section name to browse. Search filters the current section without losing edits.

RNC browses IPv4 mDNS for `_http._tcp` and `_config._udp`. It also broadcasts the read-only RemoteConfig query `?list#` on UDP port 10501. Manual lookup tries HTTP first, then a direct UDP query. **UDP discovery only** means RNC can show device details but needs the HTTP service for configuration, Identify and Reboot.

### Preview, save and undo

| Action | What happens |
| --- | --- |
| **Undo** | Restores one field. Inside the colour picker it returns to the colour you opened. |
| **Revert** | Reloads saved panel calibration from the device and keeps unrelated edits. |
| **Discard** | Drops pending edits in the current section and restores previews. |
| **Save** | Writes the configuration. Check the save bar for pending changes and reboot guidance. |
| **Reboot** | Restarts the device and interrupts output. RNC never reboots automatically. |

Reload before editing if another controller has changed the settings. Changing network settings can disconnect the node. On devices with a status display, **Display** assigns labels to six rows. Selecting an existing label swaps rows. Edit the actual addresses under **Network**.

## HUB75 RGB panels

### Set up the layout

Open **Panel output → Panel layout** to configure one 64×32 tile or a 64×64 pair. For two tiles, choose stacked or side by side. Viewed from the front, select the tile wired directly to the controller and set each tile’s rotation. Panel 1 always follows the first connector in the chain.

![Panel layout with side-by-side tiles, wiring order, rotation and the sACN universe range](docs/screenshots/panel-layout.png)

- **Check seam** draws a grid. Yellow should appear only around the outside of the display.
- **Check orientation** draws four ramps. Red should be on top and grey on the bottom, increasing from left to right.
- **Save** applies wiring and redraws the pattern. Changing the tile count requires a reboot. The sACN page shows the active and configured universe ranges when they differ.

**Test patterns take over the physical display immediately.** The sACN stream and failsafe continue in the background. Closing RNC, saving or reverting calibration leaves a pattern active. Choose **Return to sACN** to restore the incoming signal or failsafe.

### Match two panels

On supported firmware, **Match panels** starts a live preview with 25% grey across both panels. Pick the brighter panel under **Adjust**. The other stays fixed as a reference.

![Guided panel matching with grey and colour tests, a reference panel and PWM adjustments](docs/screenshots/panel-matching.png)

1. Reduce brightness until the seam fades. Check 75% grey for highlight differences.
2. Compare red, green and blue in turn. Reduce the corresponding gain on the brighter side.
3. Use 50% grey to match midtones. Increasing gamma darkens them. Recheck shadows at 25% grey.
4. Choose **Check bands** to compare all steps across the seam. **Finish matching** restores the previous pattern. **Save** keeps both profiles.

For manual adjustment, enable **Adjust separately**. **Copy panel 1** copies all five values to Panel 2. Turn separate adjustment off and save to link both panels to Panel 1. **Neutral colour** resets gamma to 1.0 and all gains to 100%, preserving brightness.

### Fine adjustment and diagnostics

Drag a slider for larger changes. Click a number to type a value, drag it horizontally for fine adjustment, or use **−** and **+** for a single step.

| Setting | Fine controls | Older firmware |
| --- | --- | --- |
| Brightness and RGB gain | 0.1 percentage points | 1 percentage point |
| Gamma | 0.01 | 0.1 |

Adjacent settings can produce the same PWM pulse count at a given shade. **Next PWM change** skips to the next setting that changes the count. The graph and counts estimate electrical drive. Compare the panels by eye or with a meter to judge actual light output.

Where available, **Half-duty PWM** uses shorter pulses. It requires brightness multiplied by each gain to stay at or below 50% of full scale on both panels. The mode resets on reboot or when that limit is exceeded. Refresh **Panel status** to check frame counts, replaced or partial frames, Ethernet receive errors and maximum encoding time on supported builds.

**Live calibration** sends edits to device RAM. A preview can survive closing RNC. When RNC finds an existing preview, it shows the initial active values until you revert or save. Older builds stage edits locally until **Save**.

## Edit LTC display colours

Select your timecode node, open **Display** and click a colour value. In the screenshot, **BigTC** is the name given to the example node.

On displays that support live colour preview, **Time** and **Colon** update as the display redraws. **Message** appears while a message is shown. **FPS**, **Info** and **Source** apply to the LTC RGB panel.

![LTC display settings and colour picker with live preview controls](docs/screenshots/bigtc-colour.png)

**Cancel** sends the opening colour back. **Done** stages the edit. **Save** writes the display file and resends changed colours. **Discard** sends back the saved colours. Preview delivery uses unacknowledged UDP. If the digits still show an old colour after saving, reboot from the device menu when it is safe to interrupt output.

## Firmware compatibility

RNC reads the device directory and chooses the format for each advertised path. A single node can expose both formats. RNC never retries a write through a different API.

| Firmware interface | Read | Save or preview |
| --- | --- | --- |
| Legacy files | `/json/directory` and wrapped `.txt` files | Send the wrapped file to `/json` |
| Modern sections | `/json/config/directory` and plain section JSON | Send JSON to the advertised path, such as `/json/config/network` |
| HUB75 live controls | `panel_preview` and `panel_pattern` in `config/dmxnode` | Preview via `/json/action/panel` and select patterns via `/json/action/pattern` |
| Legacy LTC display colours | `ldisplay.txt` | UDP port 10258, `7seg!rgb#<index>RRGGBB`, indices 0–5 in the order listed above |

RNC uses `/json/status/identify` to distinguish numeric and boolean action flags. It excludes known read-only fields from saves and checks modern display layouts, HUB75 calibration and universe assignments by reading them back. Unconfirmed edits stay pending.

## Development

Run `flutter analyze` and `flutter test` to check changes. Discovery tests use local sockets.

The [firmware inventory](docs/firmware.md) lists candidate routes and fields. To refresh it and the generated Dart form definitions, supply the modern and legacy firmware checkouts as read-only inputs.

```sh
python3 scripts/profile-firmware.py ~/dev/opi/rpidmx512 ~/dev/rpidmx512
dart format lib/firmware_forms.dart
flutter analyze
flutter test
```

Review generated changes against the firmware’s JSON setters. Dynamic controls, validation and reboot guidance live in [firmware_settings.dart](lib/firmware_settings.dart). Section families and field groups live in [section_profile.dart](lib/section_profile.dart).

[Licence](LICENCE) · [Original demo](LastestDemo.gif) · [GD32 board photo](gd32f107r.png)
