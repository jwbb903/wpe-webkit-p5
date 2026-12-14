#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 jwbb903 -- see LICENSE (附加条款: 非作者授权禁止使用)

# ---------------------------------------------------------------------------
# ABI 门禁：保证产物能在 p5 上加载
#
#   p5 实测：      GLIBC 2.29   GLIBCXX 3.4.28 (libstdc++ 6.0.28)
#
# 三条规则：
#   1. 任何一个 .so 引用的最高 GLIBC 符号版本必须 <= GLIBC_MAX
#   2. 关键运行库必须在产物里
#   3. DT_NEEDED 必须落在「产物里的库」「设备 glibc 核心库」「设备厂商库」里
#
# ABI_STRICT=1 时越界即失败；默认只报告（写到 abi-report.txt），
# 因为个别库越界可能不影响实际运行，需要人工判断后再决定是否排除。
# ---------------------------------------------------------------------------
set -uo pipefail

ROOT="${1:-output/target}"
GLIBC_MAX="${GLIBC_MAX:-2.29}"
ABI_STRICT="${ABI_STRICT:-0}"
REPORT="${ABI_REPORT:-abi-report.txt}"

GLIBC_CORE="libc.so.6 libm.so.6 libmvec.so.1 libpthread.so.0 libdl.so.2
librt.so.1 libresolv.so.2 libutil.so.1 libnsl.so.1 libanl.so.1
libcrypt.so.1 ld-linux-aarch64.so.1 libBrokenLocale.so.1 libthread_db.so.1"

DEVICE_LIBS="libmali.so.1 libgbm.so.1 libEGL.so.1 libGLESv2.so.2 \
libdrm.so.2 libwayland-client.so.0 libwayland-server.so.0"

verlte() { [ "$(printf '%s\n%s\n' "$1" "$2" | sort -V | head -1)" = "$1" ]; }

: > "$REPORT"
say() { echo "$*" | tee -a "$REPORT"; }

say "# ABI 报告  $(date -u +%Y-%m-%dT%H:%M:%SZ)"
say "GLIBC_MAX=$GLIBC_MAX  ABI_STRICT=$ABI_STRICT"
say ""

say "==> 门禁 1：GLIBC 符号上限 ($GLIBC_MAX)"
fails=0; n=0
while IFS= read -r -d '' so; do
  n=$((n + 1))
  # glibc 核心库不打包（设备自带 2.29），它们自身当然带 2.30 符号，不算越界
  case "$(basename "$so")" in
    libc-*.so|libc.so*|libpthread-*.so|libpthread.so*|libm-*.so|libm.so*|ld-*.so*|libdl-*.so|libdl.so*|librt-*.so|librt.so*) continue ;;
  esac
  maxv=$(readelf -V --wide "$so" 2>/dev/null \
         | grep -oE 'GLIBC_2\.[0-9]+' | sed 's/^GLIBC_//' | sort -uV | tail -1)
  [ -z "$maxv" ] && continue
  if ! verlte "$maxv" "$GLIBC_MAX"; then
    fails=$((fails + 1))
    say "  ✗ ${so#./}  需要 GLIBC_$maxv"
    # 具体是哪些符号越界
    readelf --dyn-syms --wide "$so" 2>/dev/null \
      | grep -oE '[A-Za-z_][A-Za-z0-9_]*@GLIBC_2\.(30|31|32|33|34|35)' \
      | sort -u | sed 's/^/        /' | tee -a "$REPORT"
    echo "::error file=$so::需要 GLIBC_$maxv，设备只有 $GLIBC_MAX"
  fi
done < <(find "$ROOT" -type f \( -name '*.so' -o -name '*.so.*' \) -print0)
say "  检查 $n 个 .so，越界 $fails 个"

say ""
say "==> 门禁 2：必需运行库存在"
libfails=0
for lib in libgcc_s.so.1 libstdc++.so.6 libWPEWebKit-1.0.so.3 libWPEBackend-fdo-1.0.so.1; do
  if find "$ROOT" -name "$lib*" -print -quit | grep -q .; then
    say "  OK  $lib"
  else
    say "  ✗  $lib 不在产物里（设备上也没有，运行会失败）"
    libfails=$((libfails + 1))
  fi
done

say ""
say "==> 门禁 3：DT_NEEDED 闭包"
provided=$(find "$ROOT" \( -type f -o -type l \) \( -name '*.so' -o -name '*.so.*' \) -printf '%f\n' | sort -u)
missing=0
while IFS= read -r -d '' so; do
  while IFS= read -r need; do
    [ -z "$need" ] && continue
    echo "$provided" | grep -qx "$need" && continue
    echo "$GLIBC_CORE" | tr ' ' '\n' | grep -qx "$need" && continue
    echo "$DEVICE_LIBS" | tr ' ' '\n' | grep -qx "$need" && continue
    say "  ✗ ${so#./} 缺 $need"
    missing=$((missing + 1))
  done < <(readelf -d --wide "$so" 2>/dev/null | sed -n 's/.*(NEEDED).*\[\(.*\)\]/\1/p')
done < <(find "$ROOT" -type f \( -name '*.so' -o -name '*.so.*' \) -print0)
say "  缺失 $missing 个"

say ""
if [ "$fails" -eq 0 ] && [ "$libfails" -eq 0 ] && [ "$missing" -eq 0 ]; then
  say "ABI 门禁全部通过"
  exit 0
fi

if [ "$ABI_STRICT" = "1" ]; then
  say "ABI 门禁失败（严格模式）"
  exit 1
fi
say "ABI 门禁有告警，非严格模式继续（详见 $REPORT）"
exit 0
