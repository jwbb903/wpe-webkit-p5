#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# 打包：
#   dist/wpe-p5-<ver>.tar.gz
#     runtime/lib/      运行期需要的 .so（设备上已有 glibc 核心库，故排除）
#     sysroot/          给后续原生模块复用（headers + .pc + staging .so）
#     manifest.json     版本 / 构建信息 / 每个文件的 sha256
# ---------------------------------------------------------------------------
set -euo pipefail

OUT="${OUT:-output}"
DIST="${DIST:-dist}"
NAME="${NAME:-wpe-p5}"
VERSION="${VERSION:-$(date -u +%Y%m%d)}"
STAGE="$DIST/stage"

GLIBC_CORE_RE='^(libc|libm|libmvec|libpthread|libdl|librt|libresolv|libutil|libnsl|libanl|libcrypt|libBrokenLocale|libthread_db)\.so|^ld-linux-aarch64\.so'
# 固件自带、绝不能用我们的版本覆盖的库。
# libmali.so.1 依赖设备上那份 libdrm 的 DRI1 老接口（drmOpen/drmFree/drmGetMagic…），
# 我们编出来的 libdrm 2.4.107 没有这些符号，覆盖过去会让 libmali 在运行期直接起不来。
DEVICE_RE='^libmali\.so|^libgbm\.so|^libEGL\.so|^libGLESv2\.so|^libdrm\.so|^libwayland-(client|server|egl|cursor)\.so'

rm -rf "$DIST"
mkdir -p "$STAGE/$NAME/runtime" "$STAGE/$NAME/sysroot"

echo "==> 收集运行库 (output/target)"
# 同时保留软链（libfoo.so.1 -> libfoo.so.1.2.3 这种是运行期必需的）
cd "$OUT/target"
find lib usr/lib -maxdepth 3 \( -type f -o -type l \) \
     \( -name '*.so' -o -name '*.so.*' \) 2>/dev/null \
  | grep -vE "$GLIBC_CORE_RE" \
  | grep -vE "$DEVICE_RE" \
  | while IFS= read -r f; do
      mkdir -p "$OLDPWD/$STAGE/$NAME/runtime/$(dirname "$f")"
      cp -a "$f" "$OLDPWD/$STAGE/$NAME/runtime/$f"
    done
cd - >/dev/null
echo "    $(find "$STAGE/$NAME/runtime" -type f | wc -l) 个文件，$(du -sh "$STAGE/$NAME/runtime" | cut -f1)"

echo "==> 收集 sysroot (output/staging，去掉静态库)"
cd "$OUT/staging"
find . \( -type f -o -type l \) \
     \( -path './usr/include/*' -o -path './usr/lib/pkgconfig/*' \
        -o -path './usr/share/pkgconfig/*' -o -name '*.so' -o -name '*.so.*' \) 2>/dev/null \
  | while IFS= read -r f; do
      mkdir -p "$OLDPWD/$STAGE/$NAME/sysroot/$(dirname "$f")"
      cp -a "$f" "$OLDPWD/$STAGE/$NAME/sysroot/$f"
    done
cd - >/dev/null
echo "    $(find "$STAGE/$NAME/sysroot" -type f | wc -l) 个文件，$(du -sh "$STAGE/$NAME/sysroot" | cut -f1)"

echo "==> 写 manifest.json"
python3 - "$STAGE/$NAME" "$VERSION" <<'PY'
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

def git(*a):
    try:
        return subprocess.check_output(a, text=True, stderr=subprocess.DEVNULL).strip()
    except Exception:
        return ""

manifest = {
    "name": "wpe-p5",
    "version": version,
    "target": {
        "arch": "aarch64",
        "cpu": "cortex-a53 tune (runs on Cortex-A55)",
        "glibc_max": "2.29",
        "glibcxx_max": "3.4.28",
        "device": "p5 / Rockchip + Mali-G52 Bifrost r25p0",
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

echo "==> 压缩"
TARBALL="$DIST/$NAME-$VERSION.tar.gz"
tar -C "$STAGE" -czf "$TARBALL" "$NAME"
ls -lh "$TARBALL"
sha256sum "$TARBALL" | tee "$TARBALL.sha256"
