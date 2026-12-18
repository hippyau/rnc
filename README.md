# RNC - Remote Node Configuration

## Application
An application for configuration of remote nodes running the firmware produced by [Arjan van Vught](https://github.com/vanvught) from his awesome project.  He has written an impressive array of very powerful and rock solid, baremetal firmwares for:

*  The OrangePi Zero (Allwinner H3) low-cost devices.
*  The GigaDevice GD32Fx07 MCU's.

OrangePi Bare-Metal Appliances such as:  
[DMX512 / RDM / Art-Net 4 / sACN E1.31 / OSC / SMPTE / Pixel controller / RGB Panel / RDMNet](https://github.com/vanvught/rpidmx512#readme).

RNC is a configuration tool for those devices. It should work across Android/IOS mobiles, and Linux/Mac/Windows desktops, to configure nodes over the network.  It is based on [Flutter](https://flutter.dev) SDK and written in Dart.

![image](https://github.com/hippyau/RNC/blob/main/LastestDemo.gif?raw=true)

![image](https://github.com/hippyau/RNC/blob/main/gd32f107r?raw=true)

## Binaries 

Binary alpha build releases are availabile for Android, GNU/Linux, MacOS & Windows. 

https://github.com/hippyau/RNC/tags

These are alpha, so the working prototype.... no signing or anything yet.

## How To Use

Currently working with latest development branch of Arjan van Vaught's awesome array of [OPi DMX RDM SACN ARTNET SMPTE LTC MIDI NTP GPS LED](https://github.com/vanvught/rpidmx512#readme) firmware appliances, this application can detect devices via mDNS and will retrieve and store configuration settings via Wifi or Ethernet. 

Be on same Local Area Network (LAN Ethernet or WiFi) as your Orange Pi (et al) devices which support AvV's JSON Configuration Framework.   

Then run the app.  

RNC looks for `_http._tcp` and `_config._udp` services over IPv4 mDNS and broadcasts the read-only RemoteConfig query `?list#` on UDP port 10501. If a node is missing, choose **Add by IP** and enter its IPv4 address. RNC checks HTTP and falls back to a direct RemoteConfig query.

### Firmware compatibility

RNC detects each node independently. You can run different generations on the same network.

| Device response | RNC behaviour |
| --- | --- |
| Legacy configuration | Reads `/json/directory` and wrapped `.txt` files. Saves the file to `/json`. |
| New configuration | Reads `/json/config/directory`. Reads and saves plain JSON at the advertised section path, such as `/json/config/network`. |
| UDP discovery only | Shows the node and output details. HTTP configuration, Identify and Reboot are unavailable. Choose **Scan again** when the node's HTTP service is ready. |

Each advertised path selects its own read and save format, including when a directory lists both kinds. RNC uses the format of `/json/status/identify` to distinguish numeric and boolean action flags on newer devices. It never retries a write using another API. Available settings depend on the firmware build.

### Editing a node

Choose a node in the sidebar. BigTC opens on its colour controls. RGB panels with a DMX Node section open on **Panel output**. The section list groups only advertised pages under Output, Protocols, Timecode, Motion, Device and Other. On small screens, tap the section name to browse. Search filters the current section by field name or group, keeping pending edits intact.

- On BigTC, **Time** and **Colon** preview as the display redraws. **Message** is visible when a message is shown. **FPS**, **Info** and **Source** are rendered only by the LTC RGB panel. These six `ldisplay.txt` colours use UDP port 10258 and `7seg!rgb#<index>RRGGBB` with indices 0–5 in that order. Delivery is unacknowledged.
- **Cancel** and picker **Undo** send the opening colour back. **Done** stages the edit. **Save** writes the full display file and resends the changed colours. **Discard** sends the last saved value for each edited colour. Other colour fields preview locally.
- **Display** on the panel assigns labels to six status rows. Choosing a label already in use swaps rows. Change addresses in **Network**.
- **Test pattern** appears at the top of **Panel output** when the node reports `panel_pattern`. Choosing a pattern immediately overrides the panel through `/json/action/pattern`. It stays active even if you close RNC. The underlying sACN stream and failsafe keep running. **Return to sACN** restores that output. Calibration applies to the pattern, and Save, Revert and Discard leave the pattern selection alone.
- **Panel output** on HUB75 groups brightness, gamma and RGB gains. Drag a slider or click its value for exact entry. The graph and grey ramps simulate the firmware’s output using the current settings. **Neutral colour** sets gamma to 1.0 and all gains to 100% while preserving brightness.
- **Panel layout** opens the sACN settings for one 64×32 tile or a 64×64 pair. Choose stacked or side by side, then select the tile connected to the controller and each tile’s rotation as viewed from the front. **Check seam** sends a grid with yellow only on the outer edges. **Check orientation** sends four ramps with red on top and grey on the bottom, increasing left to right. Save wiring to redraw the pattern, then **Return to sACN**. Changing tile count needs a reboot. RNC shows the running and configured universe ranges while they differ.
- **Match panels** enables separate previews and starts with 25% grey on both panels. Select the brighter panel under **Adjust**. The other panel stays fixed as the reference. Match brightness, then red, green and blue gains. Use 50% grey for gamma and 25% to check shadows. **Check bands** shows equal steps on either side of the seam. Compare by eye or with a meter. The pulse counts predict electrical drive only. **Next PWM change** skips settings that give the same count at the selected input. **Finish matching** restores the previous pattern. **Save** keeps both profiles.
- On two-panel firmware with separate correction profiles, choose **Panel matching · Grey + RGB** and turn on **Adjust separately**. Panel 1 connects to the controller. The position labels follow the active wiring. Match brightness and RGB gains on the brightest grey, then adjust gamma on the midtones. Check the seam with 25%, 50% and 75% grey. **Copy panel 1** copies all five settings to Panel 2. Turn separate adjustment off and save to use Panel 1 settings for both.
- **Half-duty PWM** appears on dual-panel nodes that report `panel_precision`. Use it to compare short and normal pulses on the same grey field. The RGB counts predict the drive for that field (50% grey by default). A short pulse lasts about half as long. The mode resets on reboot or if any gain multiplied by brightness exceeds 50% of full scale. This action does not save calibration.
- For fine adjustment, drag the number horizontally or use **−** and **+**. Each step adjusts brightness or RGB gain by 0.1 percentage points, or gamma by 0.01. Older firmware uses 1 percentage point and 0.1 gamma. Adjacent settings can produce the same PWM count for a given shade. Click the number for direct entry. Drag the slider for larger changes.
- **Live calibration** appears when the firmware reports `panel_preview`. RNC sends calibration to `/json/action/panel` while editing. The preview stays in RAM if you close RNC. **Revert** reloads saved calibration while preserving unrelated edits. **Discard** drops all changes in the section. **Save** persists the settings without a reboot. When an existing preview is detected, the comparison shows the initial active values because the saved values are unavailable until Revert. Older panels stage calibration locally until Save.
- Reload **Panel output** to refresh status. **sACN** sets the first universe and shows the full range from the reported count.
- The save bar lists pending edits. Use the undo arrow on an edited field or **Discard** to restore the whole section.
- **Save** sends the section in one request (only the calibration and edited settings on calibration-capable panels), excluding known read-only values such as panel telemetry, universe count and secondary IP. Reload before editing if another controller has changed the file. RNC reads back modern display layouts, HUB75 DMX settings and panel universe assignments after saving. Unconfirmed edits stay pending.
- Apply guidance comes from known firmware handlers for the advertised section and field. Unrecognised behaviour is marked unknown. Modern panel changes apply on save. Network changes can disconnect the device. If the BigTC digits do not show the saved colours, **Reboot** from the device menu reloads the saved display file. RNC never reboots automatically. The reminder tracks saves during the current device session and clears on an acknowledged reboot request.

### Keeping firmware profiles current

The [configuration inventory](docs/firmware.md) covers the compiled route choices and candidate fields. Run the following from this repo to refresh the inventory and Dart definitions for static ranges, switches and choices. Both firmware checkouts are read-only inputs.

```sh
python3 scripts/profile-firmware.py ~/dev/opi/rpidmx512 ~/dev/rpidmx512
dart format lib/firmware_forms.dart
flutter analyze
flutter test
```

Review generated changes against the JSON setters. Dynamic controls, validation and reboot guidance live in `lib/firmware_settings.dart`. Section families and field groups live in `lib/section_profile.dart`. Unrecognised paths keep their advertised labels.

## Linux desktop build

The x64 release was tested on Ubuntu 24.04 with Flutter 3.50.3 (Dart 3.14.3). With Flutter on your PATH, CMake, Ninja, pkg-config and the C++ development libraries installed, run the following from the repo root.

```sh
sudo ./scripts/install-linux-deps.sh
./run.sh
```

The launcher builds the release if missing. Use `./run.sh --build` to rebuild and launch after source changes.

Keep the executable together with its `lib` and `data` directories. Run `flutter analyze` and `flutter test` to check the code, including discovery against a local test server.

## Getting Started Compiling & Developing

A few tips / resources to get you started if this is your first Flutter project:

- [Installing Flutter](https://flutter.dev/docs/get-started/install) - This is a really good guide, follow step by step, have working environment in less than half an hour.

```flutter doctor``` is very useful tool, but you don't need everything depending on what your are doing....

* To build the MacOS Desktop app or IOS app, you'll need a running MacOS instance with xcode installed.
* To build Windows Desktop app, you'll need to be on Windows and have at least Community Visual Studio 2019 with C++ 
* To build GNU/Linux Desktop, you'll need to be on GNU/Linux.
* To build Android APK's, you'll need Android Studio installed on any platform.

When developing with Android, using `adb connect ip.of.my.phone` after enabling Development Options for Android phone is a quick way to get connected to real hardware.

Microsoft VS Code is a great IDE for developing with Flutter (IMHO).  Install the Flutter extention, it just makes life so much easier.  You can select device in bottom left corner, and F5 to compile/debug... Almost turn-key.


- Clone this repo into something like `~/development/rnc` and try ```flutter build windows``` for example.

Note:  you may need to rename the folder from `RNC` to `rnc` if you have some weird build issued.

For help getting started with Flutter, view our
[online documentation](https://flutter.dev/docs), which offers tutorials,
samples, guidance on mobile development, and a full API reference.

