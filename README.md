<h1 align="center">Funkin' Native</h1>

<p align="center">
  A native PlayStation 4 port of <a href="https://github.com/FunkinCrew/Funkin">Friday Night Funkin'</a> 0.8.7,
  built from the official source code with Haxe, HaxeFlixel, OpenFL and Lime.
</p>

<p align="center">
  <img alt="Platform" src="https://img.shields.io/badge/platform-PS4%20(homebrew)-003791">
  <img alt="Game" src="https://img.shields.io/badge/FNF-0.8.7-a64ac9">
  <img alt="Status" src="https://img.shields.io/badge/status-playable-2ea44f">
  <img alt="Version" src="https://img.shields.io/badge/version-1.0.0-0a84c1">
</p>

<p align="center">By <b>KSOFCC</b> from <b>Roberix Studios</b></p>

> [!IMPORTANT]
> This project does **not** include the game's art, music or videos. You build them from your own copy of the
> official 0.8.7 assets with the data kit. Running it requires a PS4 that can run homebrew.

> [!NOTE]
> Fan project. Not affiliated with, endorsed by or sponsored by The Funkin' Crew Inc. or Sony Interactive
> Entertainment. The package icon comes from the official mobile release and belongs to The Funkin' Crew Inc.

---

## Table of contents
- [What this is](#what-this-is)
- [Features](#features)
- [Requirements](#requirements)
- [Installation](#installation)
- [Controls](#controls)
- [Options](#options)
- [Mods](#mods)
- [Files on the console](#files-on-the-console)
- [Troubleshooting](#troubleshooting)
- [Building from source](#building-from-source)
- [How it works](#how-it-works)
- [Credits](#credits)
- [License](#license)

## What this is

Friday Night Funkin' is written in Haxe and runs on HaxeFlixel, OpenFL and Lime. Lime has no PlayStation 4
backend, so this port adds one: window, input, audio, video and file access are written against the PS4's own
libraries, the game renders through an OpenGL ES layer on top of the PS4's GNM graphics API, and everything is
built with the [OpenOrbis](https://github.com/OpenOrbis/OpenOrbis-PS4-Toolchain) toolchain. The game code is the
official 0.8.7 source with a small set of changes for the console.

A very small number of specific elements, such as shaders, were written with the help of Claude-based tools.
Everything else—testing on actual hardware, design decisions, debugging, and the code that was modified or created was carried out entirely by me.

## Features

### Gameplay
- Every week of 0.8.7, Weekend 1, Erect and Nightmare difficulties, Pico mixes, Freeplay and saves
- DualShock 4 support, plus optional USB keyboard and mouse
- Settings, saves and logs live in `/data/FridayNative`, so they survive reinstalling the PKG

### Graphics and video
- GPU rendering on GNM through [PS4GL_GNM](https://github.com/markabrazuk336-maker/PS4GL_GNM)
- Precompiled shaders: the console has no shader compiler, so every shader ships ready to use
- Cutscenes through the PS4 video player, with a built-in FFmpeg player for the MP4, MKV and WebM files it
  can't play

### Mods
- V-Slice mods made for 0.8.x, including mod fonts and mod videos, with no conversion needed
- A Mods page in the game's own Options menu: turn mods on and off and change their load order
- Safe mode: hold **L1 + R1** while the game starts to turn every mod off

## Requirements

- A PS4 or PS4 Pro on a firmware that can run homebrew (for example with GoldHEN)
- A way to copy files to the console (FTP is easiest)
- A Windows PC with PowerShell 5.1 or newer, to run the data kit
- **Your own copy** of the Friday Night Funkin' 0.8.7 assets
  ([FunkinCrew/funkin.assets](https://github.com/FunkinCrew/funkin.assets))

## Installation

1. Download `FunkinNative-<version>.pkg` and `FunkinNative-<version>-datakit.zip` from [Releases](../../releases).
   Check them with `SHA256SUMS.txt` from the same release.
2. Unzip the data kit and follow its `README.md` to build the `FridayNative` folder from the official assets.
3. Copy the **contents** of that folder to `/data/FridayNative` on the console over FTP.
4. Install the PKG with your homebrew package installer and start the game.

If the assets are missing or incomplete, the game shows a screen that lists the files it could not find.

## Controls

| Button | Action |
| --- | --- |
| D-pad / left stick | Notes and menus |
| Cross | Accept |
| Circle | Back |
| Options | Pause |
| Triangle / Square | Move a mod up / down in **Options → Mods** |
| L1 + R1 (hold while the game starts) | Safe mode: turn every mod off |

## Options

The console settings sit in the game's own **Options** menu, next to the original ones.

| Page | What's in it |
| --- | --- |
| **Preferences** | Master Volume, Performance Panel (Off / FPS Only / Full), USB Keyboard, USB Mouse |
| **Mods** | Every mod in the mods folder with its description, Turn All Off, Apply and Restart |

USB keyboard and mouse changes apply after a restart.

## Mods

1. Copy each mod folder (the one with `_polymod_meta.json`) into `/data/FridayNative/mods/`.
2. Open **Options → Mods**. New mods start turned off: turn on the ones you want and set their order with
   Triangle / Square. Mods lower in the list override the ones above them.
3. Choose **Apply and Restart**.

> [!NOTE]
> Only V-Slice mods for 0.8.x (`"api_version": "0.8.x"`) work. Mods made for older versions show greyed out.
> Psych Engine and Codename Engine mods are not supported.

> [!TIP]
> Mods with very large sprite sheets load slowly. Turn on one big mod at a time.

## Files on the console

Everything lives in `/data/FridayNative/`:

| Path | What it is |
| --- | --- |
| `assets/` | The game data built by the data kit |
| `mods/` | Your mods |
| `native_mods.txt` | Mod order and which mods are off (written by **Options → Mods**) |
| `native_settings.txt` | Performance panel and volume |
| `input_config.txt` | USB keyboard and mouse on/off |
| `gpu_config.txt` | GPU memory pool and video player settings (created by the game if missing) |
| `shader_cache.bin` | Extra shaders that come with the data kit |
| `lime.log`, `game_log.txt`, `crash.log` | Logs of the last run (attach these to bug reports) |

### gpu_config.txt

| Key | Effect |
| --- | --- |
| `gnm_video_pool = 2048M` | GPU memory pool. Big mods need 2048M |
| `video_decoder = auto` | `auto`, `avplayer` (PS4 video player only) or `software` (FFmpeg only) |

## Troubleshooting

- **"Game assets not found":** the *contents* of the data kit output go in `/data/FridayNative`, so the path is
  `/data/FridayNative/assets/...`, not `/data/FridayNative/FridayNative/...`.
- **The game won't start after turning on a mod:** hold **L1 + R1** while it starts, then turn mods back on one
  by one in **Options → Mods**.
- **White or missing sprites in big mods:** `gpu_config.txt` needs `gnm_video_pool = 2048M`. Delete the file and
  the game writes it again with that value.
- **A cutscene has sound but no picture:** set `video_decoder = software` in `gpu_config.txt`. 10-bit videos are
  not supported; nearly every mod uses 8-bit.
- **Crashes:** open an [issue](../../issues) with your firmware version, what you did, and `lime.log`,
  `game_log.txt` and `crash.log`.

## Building from source

> [!NOTE]
> Windows 10/11 with PowerShell 5.1 or newer. The scripts expect the project at `S:\KSOFCC\FridayNative` and
> OpenOrbis at `S:\OpenOrbis\PS4Toolchain`; change `$Root` and `$OO` at the top of the scripts for another layout.

You need:
- [OpenOrbis PS4 Toolchain](https://github.com/OpenOrbis/OpenOrbis-PS4-Toolchain)
- Haxe 4 and Git
- [MSYS2](https://www.msys2.org), only to build FFmpeg. In the **MSYS2 MSYS** shell, run once:
  `pacman -S --needed make nasm curl tar xz diffutils gcc`

```powershell
# 1. Get the source. apply_overlay downloads the libraries and puts this port's changes on top
git clone https://github.com/KSOFCCS/FunkinNative.git S:\KSOFCC\FridayNative
Set-Location S:\KSOFCC\FridayNative
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\setup\apply_overlay.ps1

# 2. One-time setup (add -Msys <folder of msys64> to build_ffmpeg if MSYS2 is not in C:\msys64)
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\setup\patch_funkin_orbis.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\setup\patch_funkin_modlist.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\build_ffmpeg.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\patch_ffmpeg_video.ps1

# 3. Build the game
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\build_lime_native.ps1 -Gnm
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\build_funkin.ps1 -Release -Gnm
```

The PKG goes to `build\`. No Sony SDK or devkit files are needed or included.

### Repository layout

| Path | What it is |
| --- | --- |
| `overlay/` | This port's changes to Lime (the Orbis backend), hxcpp, OpenFL and the game |
| `ps4/haxe/` | Console-side Haxe code: settings, mods, performance panel, logs, missing-assets screen |
| `ps4/haxe_override/` | Small library overrides used only by this port |
| `scripts/` | Build, setup and data scripts |
| `gnm/` | GNM renderer glue |
| `shaders/` | Shader overrides and sources for the precompiled cache |
| `assets/sce_sys/` | PKG metadata and icon |
| `third_party/` | Submodules: the game, Lime, OpenFL, hxcpp, PS4GL_GNM and others |

## How it works

- **Lime backend:** a new Orbis backend for Lime handles the window, the DualShock 4, USB keyboard and mouse,
  file paths and the main loop. Audio goes through a small OpenAL-compatible mixer on `sceAudioOut`.
- **Graphics:** OpenFL draws with OpenGL ES, and PS4GL_GNM turns that into GNM commands. Very large textures are
  stored at half size when video memory runs low.
- **Shaders:** the PS4 can't compile GLSL at runtime, so the game's shaders are compiled on a PC into a cache
  that ships in the PKG; the data kit adds a few more.
- **Video:** cutscenes play through the PS4's AvPlayer when the file suits it, and through a software FFmpeg
  player otherwise.
- **Haxe:** hxcpp gets an Orbis toolchain, and the game runs from its official source with a few changes for the
  console (mod list, options pages, logging).

## Credits

- **Friday Night Funkin'** by The Funkin' Crew Inc. (ninjamuffin99, PhantomArcade, Kawai Sprite, evilsk8r and
  everyone credited in the game)
- **HaxeFlixel**, **OpenFL**, **Lime**, **Haxe**, **hxcpp** and **Polymod** by their authors
- **[PS4GL_GNM](https://github.com/markabrazuk336-maker/PS4GL_GNM)** for the GNM graphics layer
- **FFmpeg** (LGPL), see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)
- The **[OpenOrbis](https://github.com/OpenOrbis)** team and the PS4 homebrew community
- Everyone who tested builds and sent logs
- Port, Orbis backend and tools: **KSOFCC** (Roberix Studios)

## License

The Friday Night Funkin' source code is licensed under the Apache License 2.0, and the changes made to it here are
under the same license (see [LICENSE.md](LICENSE.md)). Each library in `third_party` keeps its own license.
The Friday Night Funkin' assets are proprietary and are not covered by any license in this repository.
