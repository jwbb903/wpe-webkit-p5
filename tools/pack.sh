#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 jwbb903 -- see LICENSE (附加条款: 非作者授权禁止使用)

# ---------------------------------------------------------------------------
# 打包：
#   dist/wpe-p5-<ver>.tar.gz
#     runtime/lib/        运行期需要的 .so（设备自带 glibc 核心库与厂商 GPU 库，故排除）
#     runtime/usr/libexec/  WPEWebProcess / WPENetworkProcess 等
#     runtime/usr/share/    WebKit 运行时资源（注入 bundle、MIME 表）+ 字体
#     sysroot/             headers + .pc + staging .so，给后续原生模块复用
#     manifest.json        版本 / 构建信息 / 每个文件的 sha256
# ---------------------------------------------------------------------------
set -uo pipefail

OUT="${OUT:-output}"
DIST="${DIST:-dist}"
NAME="${NAME:-wpe-p5}"
VERSION="${VERSION:-$(date -u +%Y%m%d)}"
STAGE="$DIST/stage"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
STAGE_ABS="$ROOT/$STAGE"

# 设备自带 glibc 核心库（含 libc-2.30.so 这类带版本号的真文件、libnss_* 模块、
# 动态链接器 ld-2.30.so / ld-linux-aarch64.so.1）——一旦被我们的 2.30 版覆盖，
# 2.29 的 glibc 会直接崩。
GLIBC_CORE_AWK='^((libc|libm|libmvec|libpthread|libdl|librt|libresolv|libutil|libnsl|libanl|libcrypt|libBrokenLocale|libthread_db|libnss_[a-z]+)(-[0-9.]+)?\.so(\.[0-9]+)*|ld-.*|ld\.so|libSegFault.*|libmemusage.*|libpcprofile.*)$'
# 固件自带、绝不能用我们的版本覆盖的库。
# libmali.so.1 依赖设备上那份 libdrm 的 DRI1 老接口（drmOpen/drmFree/drmGetMagic…），
# 我们编出来的 libdrm 2.4.107 没有这些符号，覆盖过去会让 libmali 在运行期直接起不来。
DEVICE_AWK='^(libmali|libgbm|libEGL|libGLESv2|libdrm|libwayland-(client|server|egl|cursor))\.so'

copy_into() { # copy_into <src> <relpath>
  # 注意：不能写成 local src="$1" rel="$2" dst="...$rel" —— bash 会在执行
  # local 之前把整行展开，$rel 那时还没赋值，set -u 下直接报「未绑定的变量」。
  local src="$1"
  local rel="$2"
  local dst="$STAGE_ABS/$NAME/$rel"
  mkdir -p "$(dirname "$dst")"
  cp -a "$src" "$dst"
}

echo "==> 运行库 (output/target/lib, usr/lib)"
n=0
while IFS= read -r f; do
  [ -z "$f" ] && continue
  copy_into "$OUT/target/$f" "runtime/$f"; n=$((n + 1))
done < <(
  cd "$OUT/target" 2>/dev/null && \
  find lib usr/lib -maxdepth 3 \( -type f -o -type l \) \
       \( -name '*.so' -o -name '*.so.*' \) 2>/dev/null \
  | awk -F/ -v c="$GLIBC_CORE_AWK" -v d="$DEVICE_AWK" \
        '{ b=$NF; if (b ~ c || b ~ d) next; print }' || true
)
echo "    $n 个"

echo "==> 进程与运行时资源"
# usr/share/glib-2.0/schemas 里的 gschemas.compiled 是 glib 的 GSettings 运行时必需；
# 字体（dejavu）没有的话网页全是豆腐块。
for d in usr/libexec usr/share/fonts usr/share/fontconfig \
         usr/share/glib-2.0/schemas usr/share/mime usr/share/icu \
         usr/share/wpe-webkit-1.0; do
  [ -e "$OUT/target/$d" ] || continue
  ( cd "$OUT/target" && find "$d" \( -type f -o -type l \) -print0 ) 2>/dev/null \
  | while IFS= read -r -d '' f; do copy_into "$OUT/target/$f" "runtime/$f"; done
  echo "    $d"
done

echo "==> sysroot (headers + pkgconfig + staging .so)"
( cd "$OUT/staging" && find . \( -type f -o -type l \) \
    \( -path './usr/include/*' -o -path './usr/lib/pkgconfig/*' \
       -o -path './usr/share/pkgconfig/*' -o -name '*.so' -o -name '*.so.*' \) -print0 ) 2>/dev/null \
| while IFS= read -r -d '' f; do
    copy_into "$OUT/staging/$f" "sysroot/$f"
  done
echo "    $(find "$STAGE_ABS/$NAME/sysroot" -type f 2>/dev/null | wc -l) 个"

echo "==> 体积"
du -sh "$STAGE_ABS/$NAME"/runtime "$STAGE_ABS/$NAME"/sysroot 2>/dev/null || true

echo "==> 写 manifest.json"
python3 - "$STAGE_ABS/$NAME" "$VERSION" <<'PY'
import hashlib, json, os, sys, subprocess

root, version = sys.argv[1], sys.argv[2]

def sha(p):
    h = hashlib.sha256()
    with open(p, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()

files = {}
for base in ("runtime", "sysroot"):
    for dirpath, _, names in os.walk(os.path.join(root, base)):
        for n in sorted(names):
            p = os.path.join(dirpath, n)
            if os.path.islink(p):
                continue
            rel = os.path.relpath(p, root)
            files[rel] = {"sha256": sha(p), "size": os.path.getsize(p)}

manifest = {
    "name": "wpe-p5",
    "version": version,
    "target": {
        "arch": "aarch64",
        "cpu": "cortex-a53 tune (runs on Cortex-A55)",
        "glibc_max": "2.29",
        "glibcxx_max": "3.4.28",
        "device": "p5 / Rockchip RK3566",
    },
    "build": {
        "buildroot": "2021.08",
        "wpewebkit": os.environ.get("WPEWEBKIT_VERSION", ""),
        "toolchain": "bootlin aarch64--glibc--stable-2020.02-2 (gcc 8.4.0, glibc 2.30)",
        "commit": os.environ.get("GITHUB_SHA", ""),
        "run": os.environ.get("GITHUB_RUN_ID", ""),
    },
    "files": files,
}
with open(os.path.join(root, "manifest.json"), "w") as f:
    json.dump(manifest, f, indent=2, sort_keys=True)
print("    %d 个文件" % len(files))
PY

echo "==> 写清单"
LIST="$DIST/listing.txt"
{
  echo "# $NAME $VERSION"
  echo
  echo "## runtime ($(find "$STAGE_ABS/$NAME/runtime" -type f 2>/dev/null | wc -l) files, $(du -sh "$STAGE_ABS/$NAME/runtime" 2>/dev/null | cut -f1))"
  ( cd "$STAGE_ABS/$NAME" && find runtime \( -type f -o -type l \) -printf '%y %10s %p\n' | sort -k3 )
  echo
  echo "## sysroot ($(find "$STAGE_ABS/$NAME/sysroot" -type f 2>/dev/null | wc -l) files, $(du -sh "$STAGE_ABS/$NAME/sysroot" 2>/dev/null | cut -f1)) — 下列仅前 200 个"
  ( cd "$STAGE_ABS/$NAME" && find sysroot -maxdepth 3 \( -type f -o -type l \) -printf '%y %10s %p\n' | sort -k3 | head -200 )
} > "$LIST" 2>/dev/null || true
wc -l "$LIST" 2>/dev/null || true

# 把 build.yml 的「工具链实况」一并带上 —— release.yml 会把它拼进 release 说明，
# 这样发布的版本永远带着自己真实的 gcc/glibc/GLIBCXX 数字，而不是写死的模板。
if [ -f toolchain.txt ]; then
  echo "==> 带上工具链实况"
  {
    echo "## 构建实况（CI 自报）"
    echo
    sed 's/^/    /' toolchain.txt
  } >> "$DIST/toolchain.txt"
fi

echo "==> 自检"
RT_ABS="$STAGE_ABS/$NAME/runtime"
LEAK="$(find "$RT_ABS" \( -name '*2.30*' -o -name 'ld-linux-*' -o -name 'libnss_*' \) -printf '%P\n' 2>/dev/null)"
if [ -n "$LEAK" ]; then
  echo "::error title=runtime 混入 glibc 2.30::$(echo "$LEAK" | tr '\n' ' ')"
  exit 1
fi
MISSING=""
for f in usr/lib/libWPEWebKit-1.0.so.3 \
         usr/lib/libWPEBackend-fdo-1.0.so.1 \
         usr/lib/libwpe-1.0.so.1 \
         lib/libgcc_s.so.1 \
         usr/lib/libstdc++.so.6 \
         usr/libexec/wpe-webkit-1.0/WPEWebProcess \
         usr/libexec/wpe-webkit-1.0/WPENetworkProcess ; do
  [ -e "$RT_ABS/$f" ] || MISSING="$MISSING $f"
done
if [ -n "$MISSING" ]; then
  echo "::error title=runtime 缺必需文件::$MISSING"
  exit 1
fi
echo "    runtime 自检通过（无 glibc 2.30 泄漏，关键文件齐备）"

echo "==> 压缩"
mkdir -p "$DIST"
TARBALL="$DIST/$NAME-$VERSION.tar.gz"
tar -C "$STAGE" -czf "$TARBALL" "$NAME"
ls -lh "$TARBALL"
sha256sum "$TARBALL" | tee "$TARBALL.sha256"
