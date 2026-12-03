#!/usr/bin/env bash
#
# 从**仓库内的 FFmpeg 源码**为 Android（TCL 电视 armeabi-v7a）交叉编译 FFmpeg（解码用）。
#
# 与 build_ffmpeg_ohos.sh 的差异（只保留必要差异，其余配置保持一致，便于两端行为对齐）：
#   - 工具链：Android NDK clang（$ANDROID_NDK_HOME），不是 OHOS LLVM
#   - target-os=android，arch=arm，cpu=armv7-a
#   - **不启用 ohcodec**（OpenHarmony AVCodec 硬解，Android 上没有）
#   - **不启用 libdav1d**（armv7 无预编译产物；AV1 暂不支持，H.264/HEVC 走 FFmpeg 内置软解足够）
#   - 产物部署到 native/app/entry/libs/armeabi-v7a/（ArkUI-X Android 构建按 ABI 目录打包）
#
# 仍保留的设计（与 OHOS 版一致）：
#   - 共享库（LGPL-2.1+）、只留解码所需组件
#   - --disable-network：取流由工程自带 HTTP 客户端 + 自定义 AVIO 完成
#   - 不在源码树内构建（复制到工作目录）
#
# 用法：
#   scripts/build_ffmpeg_android.sh [armeabi-v7a|arm64-v8a|all] [输出目录]
#   默认输出：<repo 父目录>/_ffmpeg-build-android/out/<abi>
set -euo pipefail

ABI_ARG="${1:-armeabi-v7a}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
WORK_ROOT="${FFMPEG_ANDROID_WORK_ROOT:-$(dirname "$REPO_ROOT")/_ffmpeg-build-android}"
OUT_ROOT="${2:-${FFMPEG_ANDROID_OUT_ROOT:-$WORK_ROOT/out}}"

FFMPEG_VERSION="8.0"
SRC_DIR="$REPO_ROOT/native/third_party/ffmpeg/source"

die() { echo "错误：$*" >&2; exit 1; }

# ── Android NDK ───────────────────────────────────────────────────────────────
if [ -z "${ANDROID_NDK_HOME:-}" ] || [ ! -d "$ANDROID_NDK_HOME" ]; then
    # 尝试从 android-env.sh 推导
    if [ -f "$SCRIPT_DIR/android-env.sh" ]; then
        # shellcheck disable=SC1091
        . "$SCRIPT_DIR/android-env.sh" >/dev/null 2>&1 || true
    fi
fi
[ -n "${ANDROID_NDK_HOME:-}" ] && [ -d "$ANDROID_NDK_HOME" ] \
    || die "找不到 Android NDK（设置 ANDROID_NDK_HOME，或先 source scripts/android-env.sh）"

NDK_BIN="$ANDROID_NDK_HOME/toolchains/llvm/prebuilt/linux-x86_64/bin"
NDK_SYSROOT="$ANDROID_NDK_HOME/toolchains/llvm/prebuilt/linux-x86_64/sysroot"
[ -d "$NDK_BIN" ] || die "找不到 NDK 工具链：$NDK_BIN"
[ -d "$NDK_SYSROOT" ] || die "找不到 NDK sysroot：$NDK_SYSROOT"

BUILD_JOBS="${BUILD_JOBS:-$(nproc)}"

# ── 源码完整性检查（与 OHOS 脚本一致）──────────────────────────────────────────
[ -d "$SRC_DIR" ] || die "找不到内置 FFmpeg 源码：$SRC_DIR"
[ -x "$SRC_DIR/configure" ] || die "FFmpeg 源码树不完整：缺少可执行的 configure"
for required in Makefile libavcodec/allcodecs.c libavformat/allformats.c libavutil/avutil.h; do
    [ -f "$SRC_DIR/$required" ] || die "FFmpeg 源码树不完整：缺少 $required"
done
echo "源码：$SRC_DIR（FFmpeg $FFMPEG_VERSION）"

build_abi() {
    local abi="$1" arch cpu triple sysroot_lib api
    case "$abi" in
        armeabi-v7a) arch="arm";    cpu="armv7-a"; triple="armv7a-linux-androideabi"; api=21 ;;
        arm64-v8a)   arch="aarch64"; cpu="armv8-a"; triple="aarch64-linux-android";      api=21 ;;
        *) die "不支持的 ABI：$abi（仅支持 armeabi-v7a / arm64-v8a）" ;;
    esac
    local cc="$NDK_BIN/${triple}${api}-clang"
    local cxx="$NDK_BIN/${triple}${api}-clang++"
    [ -x "$cc" ] || die "找不到编译器：$cc"
    sysroot_lib="$NDK_SYSROOT/usr/lib/$( [ "$arch" = "arm" ] && echo arm-linux-androideabi || echo aarch64-linux-android )"

    local work="$OUT_ROOT/work-$abi"
    local prefix="$OUT_ROOT/$abi"
    local libs_dir="$REPO_ROOT/native/app/entry/libs/$abi"

    echo "==================== 构建 $abi（$triple$api，$cpu） ===================="
    rm -rf "$work" "$prefix"
    mkdir -p "$work" "$prefix"
    # 不保留属主/时间戳：工作目录可能落在 OVFS/网络盘上，cp -a 会在"保留属性"上直接失败
    cp -r "$SRC_DIR/." "$work/"

    pushd "$work" >/dev/null

    # 解码器/解复用器/解析器集合与 OHOS 版一致，但去掉 ohcodec / libdav1d / av1（无 dav1d 时
    # FFmpeg 内置 av1 软解太慢，且电视端 AV1 内容少；遇到时播放器会明确报"不支持"）。
    local decoders="h264,hevc,mpeg2video,mpeg4,msmpeg4v3,vc1,wmv3,vp8,vp9,theora,flv,mjpeg,prores,\
aac,aac_latm,ac3,eac3,dca,truehd,mlp,flac,mp3,opus,vorbis,alac,pcm_s16le,pcm_s24le,pcm_bluray,pcm_dvd,pcm_f32le,\
subrip,ass,ssa,dvd_subtitle,hdmv_pgs_subtitle,webvtt,text"
    local demuxers="matroska,mov,mp4,mpegts,mpegps,avi,flv,asf,ogg,wav,flac,mp3,webm_dash_manifest,\
hls,concat,image2,srt,ass,webvtt_raw,sup,pgs"
    local parsers="h264,hevc,mpeg4video,mpegvideo,vc1,vp9,av1,aac,ac3,dca,flac,mpegaudio,opus,vorbis"

    ./configure \
        --prefix="$prefix" \
        --target-os=android \
        --arch="$arch" \
        --cpu="$cpu" \
        --enable-cross-compile \
        --cc="$cc" \
        --cxx="$cxx" \
        --ar="$NDK_BIN/llvm-ar" \
        --nm="$NDK_BIN/llvm-nm" \
        --ranlib="$NDK_BIN/llvm-ranlib" \
        --strip="$NDK_BIN/llvm-strip" \
        --sysroot="$NDK_SYSROOT" \
        --extra-cflags="--sysroot=$NDK_SYSROOT -fPIC -O2" \
        --extra-ldflags="--sysroot=$NDK_SYSROOT" \
        --enable-shared \
        --disable-static \
        --enable-pic \
        --disable-asm \
        --disable-programs \
        --disable-doc \
        --disable-network \
        --disable-avdevice \
        --disable-avfilter \
        --disable-encoders \
        --disable-muxers \
        --disable-bsfs \
        --enable-bsf=h264_mp4toannexb,hevc_mp4toannexb \
        --disable-filters \
        --disable-devices \
        --disable-hwaccels \
        --disable-vulkan \
        --disable-vaapi \
        --disable-vdpau \
        --disable-cuda-llvm \
        --disable-nvdec \
        --disable-nvenc \
        --disable-d3d11va \
        --disable-dxva2 \
        --disable-mediacodec \
        --disable-jni \
        --disable-videotoolbox \
        --disable-libdrm \
        --enable-protocol=file \
        --disable-iconv \
        --enable-encoder=png,mjpeg \
        --enable-muxer=image2 \
        --enable-decoder="${decoders}" \
        --enable-demuxer="${demuxers}" \
        --enable-parser="${parsers}" \
        > "$OUT_ROOT/configure-$abi.log" 2>&1 || { tail -40 "$OUT_ROOT/configure-$abi.log"; die "configure 失败（$abi），日志：$OUT_ROOT/configure-$abi.log"; }

    make -j"$BUILD_JOBS" > "$OUT_ROOT/make-$abi.log" 2>&1 || { tail -40 "$OUT_ROOT/make-$abi.log"; die "make 失败（$abi），日志：$OUT_ROOT/make-$abi.log"; }
    make install > "$OUT_ROOT/install-$abi.log" 2>&1 || { tail -20 "$OUT_ROOT/install-$abi.log"; die "make install 失败（$abi）"; }

    popd >/dev/null

    echo "---- $abi 产物 ----"
    ls -1 "$prefix/lib" | sed 's/^/    /'

    # 部署：libX.so（链接用）+ SONAME 名字（运行时查找）
    mkdir -p "$libs_dir"
    rm -f "$libs_dir"/libavformat.so* "$libs_dir"/libavcodec.so* \
          "$libs_dir"/libavutil.so* "$libs_dir"/libswscale.so* \
          "$libs_dir"/libswresample.so*
    for f in libavformat libavcodec libavutil libswscale libswresample; do
        cp -Lf "$prefix/lib/$f.so" "$libs_dir/$f.so"
        local soname
        soname="$(readelf -d "$prefix/lib/$f.so" 2>/dev/null | sed -n 's/.*SONAME.*\[\(.*\)\]/\1/p')"
        if [ -n "$soname" ]; then
            cp -Lf "$prefix/lib/$soname" "$libs_dir/$soname"
        else
            echo "警告：$f.so 没有 SONAME" >&2
        fi
    done
    echo "---- 部署完成：$libs_dir ----"
    ls -la "$libs_dir" | sed 's/^/    /'
}

case "$ABI_ARG" in
    all) build_abi armeabi-v7a; build_abi arm64-v8a ;;
    *)   build_abi "$ABI_ARG" ;;
esac

echo "完成。产物目录：$OUT_ROOT"
