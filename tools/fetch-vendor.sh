#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 jwbb903 -- see LICENSE (附加条款: 非作者授权禁止使用)

# ---------------------------------------------------------------------------
# 抓取 p5 的厂商 GPU 二进制（从真机）与 Khronos 头文件（从公网）
#
# 为什么需要厂商二进制：
#   设备上 /usr/lib/libEGL.so.1 与 libGLESv2.so.2 只是 5.7KB 的「转发壳」，
#   DT_NEEDED libmali.so.1，自身导出 0 个 EGL/GLES 符号。
#   真正的实现是 /usr/lib/libmali.so.1（18MB，导出 eglGetDisplay 等）。
#   所以链接期必须直接对 libmali.so.1 建 -lEGL / -lGLESv2 软链，
#   这样 DT_NEEDED 就是 libmali.so.1 —— 设备上正好有。
#
# 产物目录：
#   br2-external/package/p5-gpu/files/lib/*.so.*
#   br2-external/package/p5-gpu/files/include/{EGL,GLES2,GLES3,KHR}
#
# 环境变量：
#   P5_HOST  设备地址（必填）
#   P5_PORT  SSH 端口（默认 22）
#   P5_USER  用户名（默认 root）
#   P5_PASS  密码（必填）
# ---------------------------------------------------------------------------
set -euo pipefail

DEST="${1:-br2-external/package/p5-gpu/files}"
HOST="${P5_HOST:?P5_HOST is required}"
PORT="${P5_PORT:-22}"
USER_="${P5_USER:-root}"
PASS="${P5_PASS:?P5_PASS is required}"

SSH=(sshpass -p "$PASS" ssh -p "$PORT" -o StrictHostKeyChecking=no
     -o UserKnownHostsFile=/dev/null -o ConnectTimeout=20 -o ServerAliveInterval=15)

mkdir -p "$DEST/lib" "$DEST/include"

is_elf() {
  [ "$(od -An -tx1 -N4 "$1" 2>/dev/null | tr -d ' \n')" = "7f454c46" ]
}

# --- 1) 厂商 GPU 二进制 -----------------------------------------------------
# libmali.so.1  : 真正的 EGL 1.5 / GLES 2.0 实现（18MB）
# libgbm.so.1   : GBM shim，导出 gbm_surface_create / gbm_bo_create
# libEGL.so.1 / libGLESv2.so.2 : 转发壳，仅作参考，不参与链接
for f in libmali.so.1 libgbm.so.1 libEGL.so.1 libGLESv2.so.2; do
  echo "==> fetching /usr/lib/$f"
  "${SSH[@]}" "$USER_@$HOST" "cat /usr/lib/$f" > "$DEST/lib/$f"
  if ! is_elf "$DEST/lib/$f"; then
    echo "::error::/usr/lib/$f 不是 ELF（设备上不存在？）"
    exit 1
  fi
  printf '    %s  %s bytes\n' "$f" "$(stat -c %s "$DEST/lib/$f")"
done

# libmali 的 SONAME 必须是 libmali.so.1，否则运行期找不到
if ! strings "$DEST/lib/libmali.so.1" | grep -qx 'libmali\.so\.1'; then
  echo "::warning::libmali.so.1 里没找到 SONAME 字符串，DT_NEEDED 可能不是 libmali.so.1"
fi
if ! strings "$DEST/lib/libmali.so.1" | grep -qx 'eglGetDisplay'; then
  echo "::error::libmali.so.1 未导出 eglGetDisplay，链接会失败"
  exit 1
fi

# --- 2) Khronos 头文件（公网）----------------------------------------------
KHR_RAW="https://raw.githubusercontent.com"
fetch() {  # fetch <url> <destfile>
  echo "==> $2"
  curl -fsSL --retry 3 --retry-delay 2 "$1" -o "$2"
}

mkdir -p "$DEST/include/EGL" "$DEST/include/GLES2" "$DEST/include/GLES3" "$DEST/include/KHR"

for h in egl.h eglext.h eglplatform.h; do
  fetch "$KHR_RAW/KhronosGroup/EGL-Registry/main/api/EGL/$h" "$DEST/include/EGL/$h"
done
for h in gl2.h gl2ext.h gl2platform.h; do
  fetch "$KHR_RAW/KhronosGroup/OpenGL-Registry/main/api/GLES2/$h" "$DEST/include/GLES2/$h"
done
for h in gl3.h gl3platform.h; do
  fetch "$KHR_RAW/KhronosGroup/OpenGL-Registry/main/api/GLES3/$h" "$DEST/include/GLES3/$h"
done
fetch "$KHR_RAW/KhronosGroup/EGL-Registry/main/api/KHR/khrplatform.h" "$DEST/include/KHR/khrplatform.h"

# gbm.h 来自 Mesa（纯头文件，标准 ABI，不依赖 wayland 头）
# WebKit 链接本身不需要它，抓不到只告警
fetch "https://gitlab.freedesktop.org/mesa/mesa/-/raw/main/src/gbm/main/gbm.h" \
      "$DEST/include/gbm.h" || echo "::warning::gbm.h 抓取失败（不影响 WebKit 链接）"

echo
echo "==> 完成，清单："
ls -l "$DEST/lib"
find "$DEST/include" -type f | sort
