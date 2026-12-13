#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# ABI 门禁：保证所有产物都能在 p5 上加载
#
#   p5 实测：      GLIBC 2.29   GLIBCXX 3.4.28 (libstdc++ 6.0.28)
#
# 两条规则：
#   1. 任何一个 .so 引用的最高 GLIBC 符号版本必须 <= GLIBC_MAX
#   2. DT_NEEDED 必须落在「我们打包的库」或「设备自带的库」里
#      —— libgcc_s/libstdc++ 我们自带（设备上虽有，但带一份更保险）
# ---------------------------------------------------------------------------
set -euo pipefail

ROOT="${1:-output/target}"
GLIBC_MAX="${GLIBC_MAX:-2.29}"

# 设备自带、我们绝不打包的 glibc 核心库
GLIBC_CORE="libc.so.6 libm.so.6 libmvec.so.1 libpthread.so.0 libdl.so.2
librt.so.1 libresolv.so.2 libutil.so.1 libnsl.so.1 libanl.so.1
libcrypt.so.1 ld-linux-aarch64.so.1 libBrokenLocale.so.1 libthread_db.so.1"

# 设备固件自带、我们不打包也不链接进 tarball 的厂商库
DEVICE_LIBS="libmali.so.1 libgbm.so.1 libEGL.so.1 libGLESv2.so.2 \
libdrm.so.2 libwayland-client.so.0 libwayland-server.so.0"

verlte() { [ "$(printf '%s\n%s\n' "$1" "$2" | sort -V | head -1)" = "$1" ]; }

echo "==> 门禁 1：GLIBC 符号上限 ($GLIBC_MAX)"
fails=0; n=0
while IFS= read -r -d '' so; do
  n=$((n + 1))
  maxv=$(readelf -V --wide "$so" 2>/dev/null \
         | grep -oE 'GLIBC_2\.[0-9]+' | sed 's/^GLIBC_//' | sort -uV | tail -1 || true)
  [ -z "$maxv" ] && continue
  if ! verlte "$maxv" "$GLIBC_MAX"; then
    echo "::error file=$so::需要 GLIBC_$maxv，设备只有 $GLIBC_MAX"
    readelf -V --wide "$so" | grep -oE 'GLIBC_2\.[0-9]+' | sort -uV | tail -3 | sed 's/^/      /'
    fails=$((fails + 1))
  fi
done < <(find "$ROOT" -type f \( -name '*.so' -o -name '*.so.*' \) -print0)
echo "    检查 $n 个 .so，越界 $fails 个"
[ "$fails" -eq 0 ] || exit 1

echo
echo "==> 门禁 2：必需运行库存在"
for lib in libgcc_s.so.1 libstdc++.so.6 libWPEWebKit-1.0.so.1 libWPEBackend-fdo-1.0.so.1; do
  if find "$ROOT" -name "$lib*" -print -quit | grep -q .; then
    echo "    OK  $lib"
  else
    echo "::error::$lib 不在产物里（设备上也没有，运行会失败）"
    fails=$((fails + 1))
  fi
done
[ "$fails" -eq 0 ] || exit 1

echo
echo "==> 门禁 3：DT_NEEDED 闭包"
provided=$(find "$ROOT" \( -type f -o -type l \) \( -name '*.so' -o -name '*.so.*' \) -printf '%f\n' | sort -u)
missing=0
while IFS= read -r -d '' so; do
  while IFS= read -r need; do
    [ -z "$need" ] && continue
    if echo "$provided" | grep -qx "$need"; then continue; fi
    if echo "$GLIBC_CORE" | tr ' ' '\n' | grep -qx "$need"; then continue; fi
    if echo "$DEVICE_LIBS" | tr ' ' '\n' | grep -qx "$need"; then continue; fi
    echo "::error file=$so::缺少依赖 $need（既不在产物里，也不在设备 glibc 核心库列表里）"
    missing=$((missing + 1))
  done < <(readelf -d --wide "$so" 2>/dev/null | sed -n 's/.*(NEEDED).*\[\(.*\)\]/\1/p')
done < <(find "$ROOT" -type f \( -name '*.so' -o -name '*.so.*' \) -print0)
echo "    缺失 $missing 个"
[ "$missing" -eq 0 ] || exit 1

echo
echo "ABI 门禁全部通过"
