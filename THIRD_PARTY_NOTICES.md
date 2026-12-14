# Third-party notices — Funkin' Native

## FFmpeg

Funkin' Native links the following FFmpeg 7.1.1 libraries statically: libavformat, libavcodec, libswresample and
libavutil.

- Project: https://ffmpeg.org
- Source of the exact version used (unmodified): https://ffmpeg.org/releases/ffmpeg-7.1.1.tar.xz
- Build: `scripts/build_ffmpeg.ps1` and `scripts/build_ffmpeg_ps4.sh` in the Funkin' Native repository, configured
  with `--disable-gpl` defaults (no `--enable-gpl`, no `--enable-nonfree`), only the decoders and demuxers the game
  uses.
- License: GNU Lesser General Public License version 2.1 or later.
  Full text: https://www.gnu.org/licenses/old-licenses/lgpl-2.1.txt

To use a modified FFmpeg, rebuild it with those scripts (or your own build of the same libraries), then rebuild the
game with `build_lime_native.ps1 -Gnm` and `build_funkin.ps1 -Release -Gnm`; all the game's source and build scripts
are in the repository.

## Friday Night Funkin'

Source code by The Funkin' Crew Inc., Apache License 2.0: https://github.com/FunkinCrew/Funkin
The game's art, music and videos are proprietary and are not included.

## HaxeFlixel, OpenFL, Lime, Haxe, hxcpp, Polymod

MIT License (see each project's repository in `third_party`).
