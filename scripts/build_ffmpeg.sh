#!/bin/bash
# 1.0.0-beta.32: compila o FFmpeg (ffmpeg e ffprobe) para o Editor de vídeo, só com o que o app usa.
# São programas separados, que o app chama por linha de comando (não são ligados ao código do app).
# Licença: GPL v2 ou mais nova, por causa da x264. Ver docs/TERCEIROS.md; o texto vai junto do app (FFMPEG-LICENCA.txt).
#
# Saída (fora do Git, ver .gitignore):
#   macos-arm64 → Vendor/ffmpeg/                 (ffmpeg, ffprobe, FFMPEG-LICENCA.txt)
#   linux-x64   → windows/vendor/ffmpeg/linux-x64/   (testes do Core)
#   win-x64     → windows/vendor/ffmpeg/win-x64/     (compilação cruzada no Linux, com mingw-w64)
#
# Uso: scripts/build_ffmpeg.sh [macos-arm64|linux-x64|win-x64]   (sem nada, usa o sistema atual; pula se já estiver pronto)
set -euo pipefail

FFMPEG_VERSION="8.1.2"
FFMPEG_SHA256="32faba5ef67340d54724941eae1425580791195312a4fd13bf6f820a2818bf22"
FFMPEG_URL="https://ffmpeg.org/releases/ffmpeg-${FFMPEG_VERSION}.tar.gz"
X264_COMMIT="baee400fa9ced6f5481a728138fed6e867b0ff7f"
X264_SHA256="436a2be54d8bc0cb05dd33ecbbcb7df9c3b57362714fcdaa3a5991189a33319b"
X264_URL="https://code.videolan.org/videolan/x264/-/archive/${X264_COMMIT}/x264-${X264_COMMIT}.tar.gz"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
if [ "$(uname -s)" = "Darwin" ]; then DEFAULT=macos-arm64; else DEFAULT=linux-x64; fi
TARGET="${1:-$DEFAULT}"
EXE=""
case "$TARGET" in
  macos-arm64) OUT="$ROOT/Vendor/ffmpeg" ;;
  linux-x64) OUT="$ROOT/windows/vendor/ffmpeg/linux-x64" ;;
  win-x64) OUT="$ROOT/windows/vendor/ffmpeg/win-x64"; EXE=".exe" ;;
  *) echo "Alvo desconhecido: $TARGET"; exit 1 ;;
esac

sha() { if command -v sha256sum >/dev/null; then sha256sum "$@"; else shasum -a 256 "$@"; fi; }
STAMP="$(sha "$ROOT/scripts/build_ffmpeg.sh" | cut -c1-16)"
if [ -f "$OUT/ffmpeg$EXE" ] && [ -f "$OUT/ffprobe$EXE" ] && [ "$(cat "$OUT/VERSION" 2>/dev/null)" = "$STAMP" ]; then
  echo "FFmpeg ${FFMPEG_VERSION} já compilado em $OUT"
  exit 0
fi

JOBS="$(sysctl -n hw.ncpu 2>/dev/null || nproc)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
PREFIX="$WORK/prefix"
mkdir -p "$PREFIX"

fetch() { # url sha256 arquivo
  echo "Baixando $1"
  curl -fsSL --retry 5 --retry-delay 3 -o "$3" "$1" && echo "$2  $3" | sha -c -
}
# O site da VideoLAN às vezes devolve uma página no lugar do arquivo. Nesse caso, o mesmo commit vem do espelho no GitHub:
# o número do commit já é a conferência do conteúdo.
X264_DIR="$WORK/x264-${X264_COMMIT}"
if fetch "$X264_URL" "$X264_SHA256" "$WORK/x264.tar.gz"; then
  tar xzf "$WORK/x264.tar.gz" -C "$WORK"
else
  echo "Usando o espelho da x264 no GitHub"
  rm -rf "$X264_DIR"
  git init -q "$X264_DIR"
  git -C "$X264_DIR" fetch -q --depth 1 https://github.com/mirror/x264.git "$X264_COMMIT"
  git -C "$X264_DIR" checkout -q --detach FETCH_HEAD
  [ "$(git -C "$X264_DIR" rev-parse HEAD)" = "$X264_COMMIT" ] || { echo "Commit inesperado no espelho da x264"; exit 1; }
  rm -rf "$X264_DIR/.git"
fi
fetch "$FFMPEG_URL" "$FFMPEG_SHA256" "$WORK/ffmpeg.tar.gz"
tar xzf "$WORK/ffmpeg.tar.gz" -C "$WORK"

X264_OPTS=()
FF_OPTS=()
CFLAGS_EXTRA=""
LDFLAGS_EXTRA=""
CROSS=""
case "$TARGET" in
  macos-arm64)
    export MACOSX_DEPLOYMENT_TARGET=14.0
    CFLAGS_EXTRA="-arch arm64 -mmacosx-version-min=14.0"
    LDFLAGS_EXTRA="-arch arm64 -mmacosx-version-min=14.0"
    X264_OPTS+=(--host=aarch64-apple-darwin)
    FF_OPTS+=(--arch=arm64 --target-os=darwin --cc=clang)
    ;;
  linux-x64)
    X264_OPTS+=(--enable-pic)
    ;;
  win-x64)
    CROSS="x86_64-w64-mingw32-"
    LDFLAGS_EXTRA="-static"
    X264_OPTS+=(--host=x86_64-w64-mingw32 --cross-prefix="$CROSS")
    FF_OPTS+=(--arch=x86_64 --target-os=mingw32 --cross-prefix="$CROSS" --enable-w32threads --disable-pthreads)
    ;;
esac

echo "== x264"
cd "$X264_DIR"
./configure --prefix="$PREFIX" --enable-static --disable-cli --disable-opencl --bit-depth=8 \
  --extra-cflags="$CFLAGS_EXTRA" --extra-ldflags="$LDFLAGS_EXTRA" "${X264_OPTS[@]}" > "$WORK/x264.log" 2>&1 || { tail -60 "$WORK/x264.log"; exit 1; }
make -j "$JOBS" >> "$WORK/x264.log" 2>&1 || { tail -60 "$WORK/x264.log"; exit 1; }
make install >> "$WORK/x264.log" 2>&1

DEMUXERS=mov,matroska,avi,mpegts,image2,image2pipe,image_png_pipe,image_jpeg_pipe,mp3,wav,aac,flac,ogg
MUXERS=mp4,mov,matroska,webm,image2,image2pipe,md5,framemd5,null,wav
DECODERS=h264,hevc,vp8,vp9,mpeg4,msmpeg4v3,mpeg2video,mjpeg,prores,png,aac,aac_latm,mp3float,mp3,opus,vorbis,flac,alac,ac3,eac3,pcm_s16le,pcm_s16be,pcm_s24le,pcm_s24be,pcm_s32le,pcm_f32le,pcm_u8,rawvideo,wrapped_avframe
ENCODERS=libx264,aac,png,mjpeg,rawvideo,pcm_s16le,wrapped_avframe
PARSERS=h264,hevc,vp8,vp9,mpeg4video,mpegvideo,mjpeg,png,aac,aac_latm,mpegaudio,opus,vorbis,flac,ac3
# h264_metadata e hevc_metadata trazem o leitor de H.264/HEVC de que o filter_units precisa
BSFS=filter_units,h264_metadata,hevc_metadata,h264_mp4toannexb,hevc_mp4toannexb,extract_extradata,aac_adtstoasc,vp9_superframe,vp9_superframe_split,null
FILTERS=scale,crop,pad,overlay,gblur,split,fps,format,setsar,setpts,settb,trim,tpad,loop,concat,xfade,fade,eq,unsharp,colorchannelmixer,setparams,transpose,hflip,vflip,rotate,null,color,testsrc2
# beta.34: Visual de filme (lutyuv, vignette, noise) e Voz e som (o resto)
FILTERS=$FILTERS,lutyuv,vignette,noise,afftdn,highpass,equalizer,acompressor,sidechaincompress,asplit
FILTERS=$FILTERS,aresample,aformat,atrim,asetpts,atempo,apad,volume,amix,alimiter,afade,acrossfade,loudnorm,anull,anullsrc,sine

echo "== FFmpeg"
cd "$WORK/ffmpeg-${FFMPEG_VERSION}"
export PKG_CONFIG_PATH="$PREFIX/lib/pkgconfig"
export PKG_CONFIG_LIBDIR="$PREFIX/lib/pkgconfig"
./configure --prefix="$PREFIX" --pkg-config=pkg-config --pkg-config-flags=--static \
  --extra-cflags="-I$PREFIX/include $CFLAGS_EXTRA" --extra-ldflags="-L$PREFIX/lib $LDFLAGS_EXTRA" \
  --enable-gpl --enable-libx264 --enable-static --disable-shared --disable-debug --disable-doc --disable-ffplay --disable-network \
  --disable-autodetect --enable-zlib --disable-everything \
  --enable-protocol=file,pipe --enable-indev=lavfi \
  --enable-demuxer=$DEMUXERS --enable-muxer=$MUXERS --enable-decoder=$DECODERS --enable-encoder=$ENCODERS \
  --enable-parser=$PARSERS --enable-bsf=$BSFS --enable-filter=$FILTERS "${FF_OPTS[@]+"${FF_OPTS[@]}"}" > "$WORK/ffmpeg.log" 2>&1 \
  || { tail -40 "$WORK/ffmpeg.log"; tail -60 ffbuild/config.log; exit 1; }
make -j "$JOBS" ffmpeg$EXE ffprobe$EXE >> "$WORK/ffmpeg.log" 2>&1 || { grep -E "error|Error" "$WORK/ffmpeg.log" | tail -40; tail -40 "$WORK/ffmpeg.log"; exit 1; }

rm -rf "$OUT"
mkdir -p "$OUT"
for t in ffmpeg ffprobe; do
  cp "$t$EXE" "$OUT/$t$EXE"
  "${CROSS}strip" "$OUT/$t$EXE"
done
if [ "$TARGET" = "macos-arm64" ]; then codesign --force --sign - "$OUT/ffmpeg" "$OUT/ffprobe"; fi

{
  echo "O IMP Criativos usa os programas ffmpeg e ffprobe para ler e gravar vídeos. Eles são programas separados,"
  echo "chamados por linha de comando, distribuídos sob a GNU General Public License, versão 2 ou mais nova."
  echo
  echo "FFmpeg ${FFMPEG_VERSION}: $FFMPEG_URL"
  echo "x264 ${X264_COMMIT}: $X264_URL"
  echo "Receita de compilação: https://github.com/marcelolucas11/imp-criativos/blob/main/scripts/build_ffmpeg.sh"
  echo
  echo "----------------------------------------------------------------------"
  cat COPYING.GPLv2
} > "$OUT/FFMPEG-LICENCA.txt"
echo "$STAMP" > "$OUT/VERSION"
echo "FFmpeg ${FFMPEG_VERSION} pronto ($TARGET):"
ls -la "$OUT"
