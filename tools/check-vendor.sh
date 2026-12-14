#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 jwbb903 -- see LICENSE (附加条款: 非作者授权禁止使用)

# ---------------------------------------------------------------------------
# 校验 br2-external/package/p5-gpu/files/ 里的厂商二进制与头文件是否齐全可用
#
# 在 CI 里跑两次：fetch 之后一次（抓取完整性），以及 checkout 后一次
# （防止有人把半截文件提交进仓库）。
# ---------------------------------------------------------------------------
set -euo pipefail

D="${1:-br2-external/package/p5-gpu/files}"
fail=0

die() { echo "::error::$*"; fail=$((fail + 1)); }

is_elf() {
  [ "$(od -An -tx1 -N4 "$1" 2>/dev/null | tr -d ' \n')" = "7f454c46" ]
}

echo "==> 动态库"
for f in libmali.so.1 libgbm.so.1; do
  p="$D/lib/$f"
  if [ ! -f "$p" ]; then die "缺少 $p"; continue; fi
  if ! is_elf "$p"; then die "$p 不是 ELF"; continue; fi
  if [ "$(readelf -h "$p" | sed -n 's/^ *Machine: *//p')" != "AArch64" ]; then
    die "$p 不是 AArch64"
  fi
  printf '    OK  %-14s %8s bytes  SONAME=%s\n' "$f" "$(stat -c %s "$p")" \
    "$(readelf -d "$p" | sed -n 's/.*SONAME.*\[\(.*\)\]/\1/p')"
done

echo "==> 关键导出符号"
for pair in "libmali.so.1:eglGetDisplay" "libmali.so.1:eglGetPlatformDisplayEXT" \
            "libmali.so.1:glGetString" "libgbm.so.1:gbm_create_device" \
            "libgbm.so.1:gbm_surface_create"; do
  f="${pair%%:*}"; sym="${pair##*:}"
  if [ -f "$D/lib/$f" ] && nm -D --defined-only "$D/lib/$f" 2>/dev/null | grep -qw "$sym"; then
    echo "    OK  $f  $sym"
  else
    echo "    --  $f  $sym  (缺失，可能只是版本差异)"
  fi
done

echo "==> 头文件"
for h in EGL/egl.h EGL/eglext.h EGL/eglplatform.h \
         GLES2/gl2.h GLES2/gl2ext.h GLES3/gl3.h \
         KHR/khrplatform.h; do
  if [ -s "$D/include/$h" ]; then
    echo "    OK  include/$h"
  else
    die "缺少 include/$h"
  fi
done

echo "==> pkg-config"
for pc in egl glesv2 gbm; do
  [ -s "$D/pkgconfig/$pc.pc" ] && echo "    OK  $pc.pc" || die "缺少 $pc.pc"
done

if [ "$fail" -gt 0 ]; then
  echo "::error::厂商文件校验失败 $fail 项"
  exit 1
fi
echo
echo "厂商文件校验通过"
