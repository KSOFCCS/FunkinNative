# Funkin' Native

A native **PlayStation 4** port of **Friday Night Funkin' 0.8.7**, built from the official source code with
Haxe, HaxeFlixel, OpenFL and Lime (with a new Orbis backend) and the OpenOrbis toolchain.

By **KSOFCC** from **Roberix Studios**.

> **Fan project.** Funkin' Native is not affiliated with, endorsed by or sponsored by The Funkin' Crew Inc. or
> Sony Interactive Entertainment. "Friday Night Funkin'" and its logo are trademarks of The Funkin' Crew Inc.
> The game's art, music and videos are **not** in this repository or in the release: you build them from your own
> copy of the official assets. The package icon comes from the official mobile release and belongs to
> The Funkin' Crew Inc.

## Features

- Every week of 0.8.7, Weekend 1, Erect and Nightmare difficulties, Pico mixes, Freeplay, saves
- Cutscene videos through the PS4 video player, with an FFmpeg software player for other formats
- GPU rendering on GNM with precompiled shaders
- V-Slice mods (api 0.8.x) from `/data/FridayNative/mods`, with mod icons, fonts and videos
- **Options → Preferences**: master volume, performance panel (off, FPS only, full), USB keyboard and mouse
- **Options → Mods**: turn mods on and off, change the load order, apply and restart
- USB keyboard and mouse support

## Install (players)

1. Download `FunkinNative-<version>.pkg`.
2. Follow `README.md` inside the data kit to build `/data/FridayNative` from the official assets
   ([FunkinCrew/funkin.assets](https://github.com/FunkinCrew/funkin.assets)) and copy it to the console over FTP.
3. Install the PKG on a jailbroken PS4.

Check the files with `SHA256SUMS.txt` from the same release.

## Controls

| Button | Action |
|---|---|
| D-pad / left stick | Notes and menus |
| Cross | Accept |
| Circle | Back |
| Options | Pause |
| L1 + R1 (hold while the game starts) | Safe mode: turns off every mod |

In Options → Mods, Triangle / Square move the selected mod up or down in the load order.

## Mods

Put V-Slice mods made for 0.8.x in `/data/FridayNative/mods/<mod folder>`. New mods start turned off: turn them
on in **Options → Mods** and choose **Apply and Restart**. Mod videos play as they are, no conversion needed. If a
mod stops the game from starting, hold **L1 + R1** while the game starts to turn every mod off. Psych Engine and Codename
Engine mods are not supported.

## Bug reports

Open an [issue](../../issues) with your firmware version, the steps, and `lime.log`, `game_log.txt` and
`crash.log` from `/data/FridayNative`.

## Building from source (developers)

### Requirements

- Windows 10/11 with PowerShell 5.1 or later
- [OpenOrbis PS4 Toolchain](https://github.com/OpenOrbis/OpenOrbis-PS4-Toolchain) at `S:\OpenOrbis\PS4Toolchain`
- Haxe 4 and Git
- [MSYS2](https://www.msys2.org) (only to build FFmpeg)

The scripts expect the project at `S:\KSOFCC\FridayNative`. For another layout, change `$Root` and `$OO` at the
top of the scripts.

### 1. Get the source

```powershell
git clone <this repository> S:\KSOFCC\FridayNative
Set-Location S:\KSOFCC\FridayNative
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\setup\apply_overlay.ps1
```

`apply_overlay.ps1` downloads the libraries in `third_party` at the versions this port uses and puts the port's
changes (the Orbis backend among them) from `overlay\` on top.

### 2. One-time setup

Patch the game and the libraries:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\setup\patch_funkin_orbis.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\setup\patch_funkin_modlist.ps1
```

Build FFmpeg for the software video player. First, in the **MSYS2 MSYS** shell:

```bash
pacman -S --needed make nasm curl tar xz diffutils gcc
```

Then in PowerShell:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\build_ffmpeg.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\patch_ffmpeg_video.ps1
```

If MSYS2 is not in `C:\msys64`, add `-Msys <folder of msys64>` to `build_ffmpeg.ps1`. Use `-NoAsm` only if
the normal build fails.

### 3. Build the game

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\build_lime_native.ps1 -Gnm
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\build_funkin.ps1 -Release -Gnm
```

Run `build_lime_native.ps1` again after any change in the Lime backend; `build_funkin.ps1` stops and asks for it
when `liblime.a` is out of date. The PKG goes to `build\pkg_funkin`.

### 4. Game data

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\stage_assets.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\convert_videos.ps1
```

`convert_videos.ps1` is optional: it makes `.ps4.mp4` copies that the hardware video player decodes. Without it,
the software player plays the original videos. Copy the result to `/data/FridayNative` on the console over FTP.

No Sony SDK or devkit files are needed or included. Do not commit them, the game assets, `tools\ffmpeg` or
anything from `build\`.

## Credits

- **Friday Night Funkin'** by The Funkin' Crew Inc. (ninjamuffin99, PhantomArcade, Kawai Sprite, evilsk8r and
  everyone credited in the game)
- **HaxeFlixel**, **OpenFL**, **Lime**, **Haxe**, **hxcpp** and **Polymod** by their authors
- **FFmpeg** (LGPL), see `THIRD_PARTY_NOTICES.md`
- **OpenOrbis** PS4 toolchain and the PS4 homebrew community
- Port, Orbis backend and tools: **KSOFCC** (Roberix Studios)

## License

The Friday Night Funkin' source code is licensed under the Apache License 2.0; the changes made to it here are
under the same license. Each library in `third_party` keeps its own license. The Friday Night Funkin' assets are
proprietary and are not covered by any license in this repository.
