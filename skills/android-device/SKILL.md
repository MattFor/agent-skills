---
name: android-device
description: 'Use when a task names an Android phone, an APK, an OBB, adb or an Android emulator. Covers installing or sideloading apps, app data and saves, screenshots and input, logs and crashes, frame rate, wireless debugging, patching and re-signing an APK, and ARM apps in an emulator.'
---

# Android device

Ask the device before you promise anything about it: its ABIs, its users, who owns a file, the frame rate.

## 1. Find the device

`droid devices` (from [agent-tools](https://github.com/MattFor/agent-tools)) prints serial, state, model, Android release and ABIs. Without it: `adb devices -l`, then `adb -s SERIAL shell getprop ro.product.cpu.abilist`.

- `unauthorized`: the user must accept the debugging prompt on the device. Say what to tap and wait.
- More than one device (a phone and an emulator): name it in every command, `droid CMD -s SERIAL …` or `ANDROID_SERIAL`. Without a serial, `droid` can take the emulator when you mean the phone.
- Wireless debugging: `droid pair HOST:PORT CODE` once, then `droid connect HOST:PORT`. The pairing dialog gives a new code and port every time, and the pairing port is not the connect port.
- A device on another network segment can be reachable from one machine only. Set `DROID_RELAY` to a command prefix (`ssh host`) and the same `droid` commands run there.
- An adb server that stays up holds the USB device and keeps polling; on some desktops that disturbs audio. `droid` stops the server that it started. Stop one that you started by hand with `adb kill-server`.

Done when one device is in state `device` and you know its ABIs and Android release.

## 2. Do the task

| Task                  | With agent-tools                                                                  | Without                                                                              |
|-----------------------|-----------------------------------------------------------------------------------|--------------------------------------------------------------------------------------|
| See the screen        | `droid shot out.png`, `droid ui [REGEX]` (text with the point to tap)             | `adb exec-out screencap -p > out.png`, `uiautomator dump`                            |
| Input                 | `droid tap X Y`, `droid tap --text REGEX`, `droid key BACK`, `droid type TEXT`    | `adb shell input tap`, `keyevent`, `text`, `swipe`                                   |
| Inspect an app        | `droid app PKG`: version, SDK levels, ABI, installer, flags, users, APKs, storage | `dumpsys package PKG`, `pm path --user 0 PKG`, `ls -ld` on its folders               |
| Install               | `droid install APK… [--obb FILE…]`                                                | `adb install -r --user 0 APK`; `install-multiple` for split APKs                     |
| Copy an installed app | `droid apk PKG DIR`                                                               | `pm path`, then `adb pull` each path and the OBB folder                              |
| Run, stop, permit     | `droid start PKG`, `droid stop PKG`, `droid grant PKG PERMISSION…`                | `am start -n`, `am force-stop`, `pm grant`, each with `--user 0`                     |
| Crash or hang         | `droid log PKG --fatal [--since SECS]`                                            | `logcat -d -b main,system,crash`; search `FATAL EXCEPTION`, `Fatal signal`, `ANR in` |
| Frame rate            | `droid fps PKG [SECS]`                                                            | `dumpsys SurfaceFlinger --latency LAYER`: the differences of column 2                |
| Emulator              | `droid emu list`, `droid emu start AVD`, `droid emu stop AVD`                     | `emulator -avd AVD -no-window -no-audio -no-snapshot -gpu swiftshader_indirect`      |

Read each screenshot as an image before the next input. Do write tests on an emulator; on the user's phone, install, uninstall and write data only on their word.

## 3. Traps

Each line gives the trap, then the check that shows it.

### Users

- With a second user (a secure folder, a work profile), a `pm` or `am` call without a user can act on the wrong one. Pass `--user 0`. Check: `pm list users`; `droid app PKG` lists the users that have the package.

### App storage

- `/sdcard/Android/data/PKG` and `/sdcard/Android/obb/PKG` belong to the app. adb reads them only where the Android release and the file's group allow it. Check: `droid app PKG` prints owner, group and mode.
- A file that the app made with its own group (not `ext_data_rw`) is closed to adb and to USB file transfer. Check: `ls` of that folder says "Permission denied".
- Write a save by overwriting the file in place (`cat new > old`). A file that adb creates belongs to `shell`, and the app cannot open it. Check: the owner in `ls -l` afterwards.
- `am force-stop` the app before you write its files: a running game writes its own copy back.
- A push into `Android/obb` can report success and write nothing (Android 11). Check: the size of the file on the device. `droid install --obb` does this. On Android 17 the push worked, and the system gave the file to the app at its first start.

### Private data

- `run-as PKG` needs a debuggable build and reaches `/data/data/PKG` only. It cannot see `/sdcard` (checked on Android 11).
- `adb backup -noapk PKG` reaches the app's external files when the build is debuggable and `allowBackup` is not false. The user confirms it on the device. The file is a 24-byte header, then a zlib stream of a tar. Checked on Android 11 and 17. Check: list the tar; on a new Android release, check that `/system/bin/bu` exists.
- `adb backup` skips an app in the stopped state (after `am force-stop`) and writes a 47-byte archive. Start the app and leave it with Home first.

### Patching and re-signing an APK

- A build with another signature installs only after an uninstall, and the uninstall deletes the app's data. Tell the user first. Get the save out before, when a route exists.
- Keep one keystore for each app: an update must carry the same signature.
- A manifest flag changes in the binary XML without apktool. The system finds an attribute by its resource id in the resource map, and the attributes of an element stay sorted by that id. Check: `aapt2 dump xmltree APK --file AndroidManifest.xml`, `aapt2 dump badging APK`.
- Order: copy every entry with its compression (a stored `resources.arsc` stays stored), `zipalign -p 4`, then `apksigner sign`. Check: `apksigner verify`. Both tools are in `$ANDROID_HOME/build-tools/VERSION/`, which is not on PATH.
- Before you patch a native library by offset, compare its hash and the bytes at the offset with the build that you analysed. Refuse any other build.
- A patch that only static analysis supports is untested. Say so until it has run on a device.

### ABIs and emulators

- A phone that lists only `arm64-v8a` refuses an APK that has 32-bit libraries only. Check: `getprop ro.product.cpu.abilist` against the folders under `lib/` in the APK.
- An x86_64 emulator image runs ARM apps only where the image translates them (the `google_apis` image of API 30 lists `arm64-v8a`). Check: the ABI list of the booted image.
- An old game can still refuse or crash in an emulator (GPU features, texture formats). A result there proves little about the phone: the phone is the test.
- A first emulator boot under load can hang: stop it and start again. Feature flags differ between emulator versions, and an unknown one is an error.

### Frame rate

- Measure before you promise a rate. A game can fix its own simulation step, whatever the display mode. Check: `droid fps PKG` against the display's refresh rate.
- A `screenrecord` video has a variable frame rate on a 90000/1 time base. An ffmpeg run that re-times it can fill memory and freeze the machine: give `-fps_mode passthrough` and a `-t` limit, or count frames with `droid fps` instead.

### Touch offset in an old full-screen game

- Android keeps a full-screen window below a display cutout unless the app sets a cutout mode. A game that draws at the size of the whole display is then squeezed into the window, and a touch lands off its target.
- Check: `dumpsys window windows` gives the window frame; in `dumpsys SurfaceFlinger`, the layer's source size differs from its display frame.
- Fix: set `layoutInDisplayCutoutMode` to `shortEdges` for the game window. A small `Application` class in an added `classes2.dex`, named in the manifest, does it without a change to the game's code.

### The user's device

- A changed volume, a new foreground app or a lost USB link means the user holds the device. Stop sending taps and keys then; installs and reads can go on.

- Never accept terms or unlock the device for the user. Tap a permission or backup dialog only on their word. Otherwise say what to tap and wait.

## 4. Report

For each claim, say where it was checked: on the device, on an emulator, or not at all. Done when every emulator and adb server that you started is stopped.
