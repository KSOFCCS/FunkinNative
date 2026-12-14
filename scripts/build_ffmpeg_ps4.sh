set -euo pipefail

FFMPEG_VERSION="${FFMPEG_VERSION:-7.1.1}"
ROOT="${ROOT:?ROOT not set}"            # project root (C:/User/FridayNative)
OO="${OO:?OO not set}"                  # OpenOrbis toolchain (S:/...)
LLVM="${LLVM:?LLVM not set}"            # LLVM bin folder with clang (S:/...)
ASM="${ASM:-1}"                         # 0 = no x86 assembly (slower decoding, for troubleshooting)

export LC_ALL=C   

ROOT="$(cygpath -u "$ROOT")"
WORK="$ROOT/build/ffmpeg"
SRC="$WORK/ffmpeg-$FFMPEG_VERSION"
OUT="$ROOT/third_party/ffmpeg/ps4"
LOG="$ROOT/build/logs/ffmpeg_configure.log"
mkdir -p "$WORK" "$OUT" "$(dirname "$LOG")"

step() { echo; echo "== $*"; }

step "[1/6] tools"
# gcc is only the "host" compiler configure insists on (small helper checks on the PC); the PS4 code uses clang
for tool in make nasm curl tar xz gcc; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        echo "missing '$tool'. In the MSYS2 shell run: pacman -S --needed make nasm curl tar xz diffutils gcc"
        exit 1
    fi
done
for tool in clang llvm-ar llvm-ranlib llvm-nm ld.lld; do
    if [ ! -e "$LLVM/$tool.exe" ] && [ ! -e "$LLVM/$tool" ]; then
        echo "missing $LLVM/$tool(.exe): pass the LLVM bin folder that has clang and lld"
        exit 1
    fi
done
for path in "$OO/include" "$OO/lib/crt1.o" "$OO/lib/libc.a"; do
    [ -e "$path" ] || { echo "OpenOrbis file not found: $path"; exit 1; }
done
echo "clang:     $("$LLVM/clang" --version | head -1)"
echo "OpenOrbis: $OO"

step "[2/6] FFmpeg $FFMPEG_VERSION source"
if [ ! -f "$SRC/configure" ]; then
    archive="$WORK/ffmpeg-$FFMPEG_VERSION.tar.xz"
    if [ ! -f "$archive" ]; then
        echo "downloading ffmpeg-$FFMPEG_VERSION.tar.xz"
        # download to .part first, so a broken download is never taken for a finished one
        curl -sSL --fail -o "$archive.part" "https://ffmpeg.org/releases/ffmpeg-$FFMPEG_VERSION.tar.xz"
        mv "$archive.part" "$archive"
    fi
    echo "extracting"
    tar --force-local -xf "$archive" -C "$WORK"
fi

step "[3/6] compiler wrapper"
# configure needs a compiler that can also link test programs: link them against the OpenOrbis crt and libc
TARGET="x86_64-pc-freebsd12-elf"
CFLAGS="--target=$TARGET -fPIC -funwind-tables -isysroot $OO -isystem $OO/include -D__PS4__ -D__ORBIS__ -O2"
# real links (no ignored symbols), so configure only enables functions the PS4 libraries really have
LDFLAGS="--target=$TARGET -fuse-ld=lld -nostdlib -L$OO/lib $OO/lib/crt1.o"
LIBS="-lc -lkernel"
echo "CFLAGS:  $CFLAGS"
echo "LDFLAGS: $LDFLAGS"

step "[4/6] configure (log: build/logs/ffmpeg_configure.log)"
cd "$SRC"
asmflag="--enable-x86asm"
[ "$ASM" = "1" ] || asmflag="--disable-x86asm"

./configure \
    --prefix="$OUT" \
    --enable-cross-compile --arch=x86_64 --target-os=freebsd --host-cc=gcc \
    --cc="$LLVM/clang" --ld="$LLVM/clang" --ar="$LLVM/llvm-ar" --ranlib="$LLVM/llvm-ranlib" --nm="$LLVM/llvm-nm" \
    --extra-cflags="$CFLAGS" --extra-ldflags="$LDFLAGS" --extra-libs="$LIBS" \
    --enable-static --disable-shared --enable-pic --disable-debug --disable-doc --disable-programs \
    --disable-autodetect --disable-network --disable-avdevice --disable-avfilter --disable-swscale --disable-postproc \
    --disable-hwaccels --disable-encoders --disable-muxers --disable-bsfs --disable-devices --disable-filters \
    --disable-everything \
    --enable-avcodec --enable-avformat --enable-avutil --enable-swresample --enable-pthreads $asmflag \
    --enable-protocol=file \
    --enable-demuxer=matroska,mov,avi,ogg,mp3,aac,flac,wav \
    --enable-parser=h264,hevc,vp8,vp9,mpeg4video,aac,mpegaudio,vorbis,opus,flac \
    --enable-decoder=h264,hevc,vp8,vp9,mpeg4,aac,aac_latm,mp3,mp3float,vorbis,opus,flac,pcm_s16le,pcm_f32le \
    > "$LOG" 2>&1 || { echo "configure failed: last lines of the log:"; tail -40 ffbuild/config.log; exit 1; }
tail -5 "$LOG"

# same fix as the PacBrew port: the PS4 libc has no usable sysctl
sed -i 's/^#define HAVE_SYSCTL 1/#define HAVE_SYSCTL 0/' config.h
grep -E "HAVE_PTHREADS|HAVE_X86ASM|HAVE_SYSCTL" config.h

step "[5/6] make"
make -j"$(nproc)"

step "[6/6] install"
make install
ls -l "$OUT/lib"
echo
echo "done: $OUT"
