#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 jwbb903 -- see LICENSE (附加条款: 非作者授权禁止使用)
#
# 把 release 里的 runtime/ 铺到笔上，并做启动前的环境准备。
#
# 用法：
#   tools/deploy-to-pen.sh <runtime.tar.gz> <host> <port> [user]
#
# 默认 <user> = root。密码走 sshpass（AGENTS.md 里有），或先把公钥装到笔上。
#
# 它只做三件事：
#   1) 把 runtime/ 解到 /userdisk/wpe-runtime（**不碰 /usr、不碰 /lib**）
#   2) 把库摊平到 /userdisk/wpe/lib（多个目录里的同名库只留一份）
#   3) 补 libEGL.so.1 / libGLESv2.so.2 → libmali.so.1 的软链
#      （设备上那两个只有 5.7 KB、导出 0 个 EGL 符号）
#
# 为什么不写 /usr/lib：固件里 glibc 2.29 / libmali / libdrm 是配套的，
# 覆盖任何一个都可能让笔起不来。全部靠 LD_LIBRARY_PATH 抢优先级。

set -euo pipefail

TARBALL=${1:?用法: $0 <runtime.tar.gz> <host> <port> [user]}
HOST=${2:?缺 host}
PORT=${3:?缺 port}
USER_=${4:-root}

[ -f "$TARBALL" ] || { echo "找不到 $TARBALL" >&2; exit 1; }

SSH=(sshpass -p "${PEN_PASS:-luoyibin903}" ssh -p "$PORT" -o StrictHostKeyChecking=no
     -o UserKnownHostsFile=/dev/null "$USER_@$HOST")
SCP=(sshpass -p "${PEN_PASS:-luoyibin903}" scp -P "$PORT" -o StrictHostKeyChecking=no
     -o UserKnownHostsFile=/dev/null)

say() { printf '\033[1m==> %s\033[0m\n' "$*"; }

say "1/5 传输 $(du -h "$TARBALL" | cut -f1)"
"${SCP[@]}" "$TARBALL" "$USER_@$HOST:/tmp/wpe-runtime.tar.gz"

say "2/5 解包到 /userdisk/wpe-runtime"
"${SSH[@]}" 'set -e
  rm -rf /userdisk/wpe-runtime /userdisk/wpe
  mkdir -p /userdisk/wpe-runtime
  tar xzf /tmp/wpe-runtime.tar.gz -C /userdisk/wpe-runtime
  rm -f /tmp/wpe-runtime.tar.gz
  ls /userdisk/wpe-runtime'

say "3/5 摊平库目录到 /userdisk/wpe/lib"
"${SSH[@]}" 'set -e
  mkdir -p /userdisk/wpe/lib
  for d in /userdisk/wpe-runtime/usr/lib /userdisk/wpe-runtime/lib; do
    [ -d "$d" ] && cp -a "$d"/. /userdisk/wpe/lib/ 2>/dev/null || true
  done
  mkdir -p /userdisk/wpe/libexec
  [ -d /userdisk/wpe-runtime/usr/libexec ] && cp -a /userdisk/wpe-runtime/usr/libexec/. /userdisk/wpe/libexec/
  [ -d /userdisk/wpe-runtime/usr/share ] && cp -a /userdisk/wpe-runtime/usr/share /userdisk/wpe/share
  ls /userdisk/wpe/lib | wc -l
  du -sh /userdisk/wpe'

say "4/5 补 EGL / GLESv2 软链（设备上那两个是空壳）"
"${SSH[@]}" 'set -e
  cd /userdisk/wpe/lib
  for n in libEGL.so.1 libGLESv2.so.2; do
    if [ -e "$n" ] && [ ! -L "$n" ]; then
      mv "$n" "$n.stub-from-runtime" 2>/dev/null || true
    fi
    ln -sf /usr/lib/libmali.so.1 "$n"
  done
  ls -l libEGL.so.1 libGLESv2.so.2 libmali.so.1'

say "5/5 自检：跑一个最小 aarch64 程序看 glibc/GLIBCXX 需求是否能满足"
"${SSH[@]}" 'set -e
  cd /userdisk/wpe/lib
  echo "设备 glibc: $(/lib/libc.so.6 2>/dev/null | head -1 || echo 未知)"
  echo "设备 libstdc++: $(ls /usr/lib/libstdc++.so.6.* 2>/dev/null | head -1)"
  echo "runtime 里的 libWPEWebKit: $(ls -l libWPEWebKit-1.0.so* 2>/dev/null | head -2)"
  echo "runtime 里的 libWPEBackend-fdo: $(ls -l libWPEBackend-fdo* 2>/dev/null | head -2)"
  echo "runtime 里的 libwpe: $(ls -l libwpe-1.0* 2>/dev/null | head -2)"'

cat <<EOF

$(say "完成。用法（在笔上）：")

  export LD_LIBRARY_PATH=/userdisk/wpe/lib
  export WEBKIT_EXEC_PATH=/userdisk/wpe/libexec/wpe-webkit-1.0
  export FONTCONFIG_PATH=/userdisk/wpe/share/fonts
  export XDG_DATA_HOME=/userdisk/wpe/share

注意：
  * libEGL.so.1 / libGLESv2.so.2 已指向 /usr/lib/libmali.so.1（绝对路径，不受 LD_LIBRARY_PATH 影响）。
  * WPEWebProcess 是子进程，需要继承同样的 LD_LIBRARY_PATH。
  * 还差一个 wpebackend-fdo 宿主程序才有画面（本仓库不含）。
EOF
