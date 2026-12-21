---
name: wine-sandbox
description: 'Use for "install this Windows game on Linux", "run this exe", "is this release safe to run", and community PC ports of mobile or console games. Runs a Windows program from an unverified source under Wine without trusting it: vets the download, a prefix with no path into the home folder, a jail with no network, fullscreen on several monitors, tests on a private display, a launcher.'
---

# Wine sandbox

A program from a release page is somebody's unsigned build. Vetting lowers the odds, the jail limits the damage. Do both.

## 1. Vet before anything runs

- Take the newest release from the project's own page. Compare each file's sha256 with the forge's digest: `gh api repos/OWNER/REPO/releases/tags/TAG --jq '.assets[] | "\(.digest)  \(.name)"'`.
- List the archive before unpacking (`unzip -l`, `7z l`, `tar -t`): no absolute paths, no `..`, no installer or script you did not expect.
- Imports of each exe and DLL: `objdump -p FILE | grep 'DLL Name'`. A game with no online part imports no `ws2_32`, `wininet`, `winhttp` or `urlmon`. Read the URLs in `strings`.
- Bundled libraries (SDL, OpenAL, runtime DLLs): compare the hash with the official build of the version they name. Signed files: `osslsigncode verify`.
- .NET and Unity Mono game code is readable. Decompile the game assembly (`ilspycmd`) and read what touches the network, the registry and files.
- Write down what you could not check, for example that the exe matches the public source. A failed check stops the install and goes to the user.

## 2. Install apart from the home folder

- One folder per game set. Keep the downloads beside it with their hashes.
- A Wine prefix of its own inside that folder, never `~/.wine`. After `wineboot -i`, remove `PREFIX/dosdevices/z:` and replace every symlink under `PREFIX/drive_c/users` with a real folder: both lead into the real home.
- Write `disable` to `PREFIX/.update-timestamp`, or the next Wine update puts the links back.
- `WINEDLLOVERRIDES='winemenubuilder.exe=d;mscoree=d;mshtml=d'` stops menu entries and the Mono and Gecko install prompts. `WINEDEBUG=-all` keeps the log quiet.

## 3. Jail

```sh
firejail --quiet --noprofile --net=none --private=GAMEROOT/home --private-tmp --caps.drop=all --nonewprivs --seccomp \
    --dbus-user=none --dbus-system=none --rmenv=SSH_AUTH_SOCK \
    --whitelist='${RUNUSER}/pulse' --whitelist='${RUNUSER}/pipewire-0' wine GAME.exe
```

- `--net=none` leaves loopback only. Check inside the jail with `ip -br link`.
- `--private=DIR` is a home of its own. `--private-tmp` hides other programs' sockets in `/tmp`.
- A game folder inside the home folder: use `--whitelist=GAMEROOT` in place of `--private`. `--private` hides the game with the rest of the home folder; `--whitelist` shows an empty home that holds only that folder.
- Each jail has its own `/tmp` and so its own wineserver. Take a lock (`flock`) so two programs never use the prefix at once.
- The two `RUNUSER` options leave only the sound sockets of `/run/user/UID`. Without them the program can use the ssh-agent and the keyring.
- The desktop's X server is a way out of the jail: a program can type into a terminal with XTEST. Run the game in gamescope and hide every X server that runs before gamescope starts, with its cookie. Without gamescope the hole stays open. Say so in the report.

    ```sh
    # only live servers: gamescope can take the number of a dead one, and the game must open that display
    mapfile -t hide < <(awk '$NF ~ "^/tmp/.X11-unix/X" && !seen[$NF]++ { print "--blacklist=" $NF }' /proc/net/unix)
    # the socket has an abstract name too, so hide the cookie and the copy that firejail puts in the private home
    hide+=(--blacklist="$HOME/.Xauthority" --blacklist=GAMEROOT/home/.Xauthority --rmenv=XAUTHORITY)
    ```

- A program that wants its online part gets no silent exception. Ask the user.

## 4. Fullscreen

Wine treats several monitors as one screen, so a fullscreen game spans them or picks the wrong one. Run it inside gamescope at one monitor's size, taken from the primary output in `xrandr --current`:

```sh
gamescope -W 1920 -H 1080 -f -- firejail … wine GAME.exe
```

On NVIDIA set `ENABLE_GAMESCOPE_WSI=0`; gamescope crashes without it. Keep a window flag in the launcher for tests.

## 5. Test without the user's screen or speakers

- Use a private X display and a null audio sink: `xlab up` from [agent-tools](https://github.com/MattFor/agent-tools), or Xvfb with `PULSE_SINK`. Check with `pactl list sink-inputs` that the stream is on the null sink.
- Drive the game to real play: a level, not the title. Screenshot it. Send clicks by window (`xlab input -w PATTERN`): a display with no window manager gives no focus.
- Software GL (llvmpipe) draws some games white, dark or untextured. A headless gamescope on the real GPU (`--backend headless`) tells a renderer fault from a broken game.
- Find the save on disk after the run, not from the readme. Start twice: the second start must read it.
- Remove your test saves, so the user's first start is fresh.

## 6. Launcher

One script: no argument lists the installed games, a name starts one, `-w` opens a window, `-h` prints the usage. No absolute home paths. Add a `.desktop` entry and an icon cut from the exe (`wrestool`, `icotool`): put it in `~/.local/share/icons/hicolor/SIZE/apps/` at 48, 128 and 256 px, then run `gtk-update-icon-cache -f -t ~/.local/share/icons/hicolor`, or menus keep the old icon.

## Report

What was vetted and how, what could not be checked, how far each test went (screenshots), where the saves are, what the jail leaves open, and what never ran on a real monitor.
