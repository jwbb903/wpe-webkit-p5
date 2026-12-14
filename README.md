# wpe-p5

**许可：** 本仓库代码为 MIT（见 `LICENSE`），并附**附加条款**：第三方专有二进制
（`libmali.so.1`、`libgbm.so.1`）不适用本许可，且**未经作者书面授权禁止商用/
公开再分发**。详见 `LICENSE` 与 `NOTICE.md`。

> **已发布：https://github.com/jwbb903/wpe-webkit-p5/releases/tag/v2.32.3-p5**
>
> 附件：`wpe-p5-2.32.3-br2021.08-20261213-6ee2019.tar.gz`（171,630,189 B）+ `.sha256` + `listing.txt`。
> 发行说明在 `RELEASE_NOTES.md`；以后再发版只需跑 `release` 工作流（传 build 的 run id + tag），
> 产物在 GitHub 内部搬运，不经过本地。

在 **GitHub Actions 上**为 p5 词典笔（Rockchip + Mali-G52，glibc 2.29）交叉编译
**WPE WebKit 2.32.3** 及整套依赖，产出一个可部署的运行时 tarball。

构建机上不需要任何本地文件：Buildroot 源码和工具链由 runner 自己下载，设备上的
厂商 GPU 二进制和 Khronos 头文件已经**提交在仓库里**（见「厂商 GPU 文件从哪来」），
CI 不需要任何 secret，也不需要连设备。

---

## 为什么是这套组合

这些数字都是**在设备上实测**出来的，不是猜的。改任何一条之前先重测：

| 项 | 设备实际情况 | 对构建的硬约束 |
|---|---|---|
| glibc | `2.29 (max)` | 工具链 glibc 不能高于 2.30，否则符号版本对不上 |
| libstdc++ | `GLIBCXX_3.4.28` | 工具链 gcc ≤ 10.3 |
| libgcc_s | `/lib/libgcc_s.so.1`（71,800 B） | 设备上有，产物仍自带一份 |
| EGL | `/usr/lib/libEGL.so.1` 只有 5.7 KB，**导出 0 个符号**，`DT_NEEDED libmali.so.1` | 必须直接链 `libmali.so.1` |
| 真实 GL 实现 | `/usr/lib/libmali.so.1`，18 MB，导出 `eglGetDisplay` / `eglGetPlatformDisplayEXT` / `glGetString` | 链接期把它当 `-lEGL` / `-lGLESv2` |
| GBM | `/usr/lib/libgbm.so.1`，导出 `gbm_surface_create` / `gbm_bo_create` | `gbm.pc` 指向它 |
| libdrm | `/usr/lib/libdrm.so.2` → `libdrm.so.2.4.0`（DRI1 时代的老版本） | 见下「libmali 的老接口」 |
| wayland | `libwayland-client.so.0.3.0` / `libwayland-server.so.0.1.0` | 同上 |
| CPU | Cortex-A55 | 用 `cortex_a53` 调优（A55 是 A53 的超集，指令兼容） |

工具链有两个选项（`build.yml` 的 `toolchain` 输入）：

### `device` —— 照设备的版本自己编（推荐）

`.github/workflows/toolchain.yml` 用 **Buildroot 2019.08.3** 在 CI 里现编一套，
把 relocatable SDK 挂到 release `toolchain-2019.08.3-gcc9.1-glibc2.29-h4.19`：

| 项 | 实测（run 49259162175 的自检输出） |
|---|---|
| SDK 体积 | 81,637,303 B（78 MB） |
| gcc | **9.1.0**（`BR2_GCC_VERSION="9.1.0"`） |
| glibc | **2.29**（sysroot/lib/libc-2.29.so） |
| libstdc++ | `6.0.26` → 最高 **GLIBCXX_3.4.26** |
| 内核头 | **4.19**（Rockchip RK3566 BSP） |
| 探针程序要求的最高符号 | `GLIBC_2.17`（空 main；用到新接口时最多到 2.29） |

设备上是 gcc 9.3 的 `libstdc++.so.6.0.28`（`GLIBCXX_3.4.28`），比我们高两个小版本，
所以产物比设备还保守、一定能跑。glibc 与设备**完全相同**（2.29），核心 ABI 风险归零。

代价：CI 要编 gcc/glibc，一次约 40 分钟（跑完这个工作流才能用 `toolchain=device`）。

### `bootlin` —— 预编译退路

选 Bootlin `aarch64--glibc--stable-2020.02-2`
（gcc 8.4.0 / binutils 2.32 / glibc 2.30 / kernel headers 4.4）：

* glibc 2.30 只比设备高一个版本，新增符号（`gettid`、`getdents64`、
  `pthread_cond_clockwait`…）libstdc++（gcc 8.4）**不会引用**，产物需求仍 ≤ 2.29；
* gcc 8.4 满足 WebKit 2.32 的「GCC ≥ 8」要求；
* 预编译，CI 省 25 分钟 —— 但 glibc/内核头与设备都不一致，是退路不是主线。

这条推理不是靠信念——`tools/check-abi.sh` 在构建后逐个 `.so` 扫 `GLIBC_2.x`
符号版本，超 2.29 直接 fail（实测 139 个库全绿）。

---

## 目录

```
.github/workflows/build.yml      主工作流：编 WPE（手动触发 / push 到 main 触发）
.github/workflows/toolchain.yml  编设备同款工具链（gcc 9.1 + glibc 2.29 + 头 4.19）
configs/wpe_p5_defconfig         WPE 配置（bootlin 工具链）
configs/wpe_p5_device_defconfig  WPE 配置（device 工具链，与设备同名 ABI）
configs/p5_toolchain_defconfig   工具链配置（Buildroot 2019.08.3）
br2-external/                    BR2_EXTERNAL 树
  Config.in / external.mk        p5-gpu 包入口
  patches/libglib2/              glib 补丁（close_range 参数，跑在 2021.08 树上）
  patches-2019/                  Buildroot 2019.08 专用的补丁（m4 1.4.18）
  package/p5-gpu/                厂商 GPU 二进制 + Khronos 头 + pkgconfig
    files/pkgconfig/*.pc         手写
    files/lib/libmali.so.1       从设备拉下来的 Mali-G52 用户态（18 MB）
    files/lib/libgbm.so.1        从设备拉下来的 GBM shim
    files/include/               Khronos EGL/GLES 头 + Mesa gbm.h
tools/
  fetch-vendor.sh                维护用：重新从设备/公网抓上面那些文件
  check-vendor.sh                校验 lib/ 里是不是真的 AArch64 ELF / 有没有导出符号
  check-abi.sh                   ABI 门禁：GLIBC 符号上限 + DT_NEEDED 闭包
  pack.sh                        打包 runtime/ + sysroot/ + manifest.json
LICENSE                          MIT + 附加条款（第三方专有库不在授权范围）
NOTICE.md                        第三方组件与许可清单
```

`br2-external/package/p5-gpu/Config.in` 里有两行 `default "p5-gpu" if BR2_PACKAGE_P5_GPU`
给 `BR2_PACKAGE_PROVIDES_LIBEGL/LIBGLES` —— 这就是 Buildroot 虚拟包的注册方式
（mesa3d 也这么写），**不需要给 Buildroot 主树打补丁**。

---

## 工作流做什么

1. 释放磁盘（runner 只有 ~14 GB 可用，构建要 ~35 GB）
2. 装主机依赖 + ccache
3. 缓存 `buildroot/dl` 和 `~/.buildroot-ccache`
4. clone Buildroot `2021.08`（WPE 包已经是 2.32.3，不用改版本）
5. 校验仓库里的厂商文件（ELF / AArch64 / 导出符号 / 头文件齐全）
7. `make defconfig` + **断言关键 kconfig 符号真的生效**
   （kconfig 会静默丢弃依赖不满足的选项，不检查的话 wpewebkit 会被无声跳过）
8. `make -j3`（4 核 16 GB，`-j3` 是稳的）
9. 打印工具链实况（gcc 版本 / glibc 版本 / libstdc++ 最高符号）
10. ABI 门禁
11. 打包 + 上传 artifact

失败时会把 `build.log` 和 `output/.config` 一起传上来，并在 job summary 里贴最后 60 行。

---

## 厂商 GPU 文件从哪来

`br2-external/package/p5-gpu/files/lib/` 里的两个 .so 是从设备上直接拉下来的：

```sh
ssh -p <port> root@<pen> 'cd /usr/lib && tar cf - libmali.so.1.9.0 libgbm.so.1' | tar xf - -C files/lib
mv files/lib/libmali.so.1.9.0 files/lib/libmali.so.1
```

设备：Rockchip RK3566（`Youdao Almond V2 Board`）。抓下来的事实：

| 文件 | 大小 | SONAME | 说明 |
|---|---|---|---|
| `libmali.so.1` | 18,007,136 | `libmali.so.1` | 1103 个导出符号，其中 109 个 `egl*`、642 个 `gl*` |
| `libgbm.so.1` | 9,936 | `libgbm.so.1` | **只导出 3 个**：`gbm_bo_create`、`gbm_format_get_name`、`gbm_surface_create` |
| `libEGL.so.1` | 5,712 | `libEGL.so.1` | 导出 0 个 EGL 符号，只 `DT_NEEDED libgbm.so.1 libmali.so.1` —— 空壳，不用它 |

重新抓：`bash tools/fetch-vendor.sh br2-external/package/p5-gpu/files`（需要
`P5_HOST`/`P5_PORT`/`P5_PASS` 环境变量），它同时会把 Khronos 头和 `gbm.h` 拉下来。

> 仓库里带着 Arm 的闭源 blob（18 MB），公开仓库意味着在分发它。
> 这份产物不会装进任何发布包，只用于链接。

### libmali 的老接口（链接期必须放宽）

`libmali.so.1` 的 `DT_NEEDED` 是
`libdrm.so.2 libwayland-client.so.0 libwayland-server.so.0 libstdc++.so.6 libgcc_s.so.1 …`，
而且它引用的是 libdrm 的 **DRI1 老接口**：

```
drmOpen drmFree drmGetBusid drmGetMagic drmAuthMagic drmSetInterfaceVersion
```

这些在新版 libdrm（Buildroot 2021.08 是 2.4.107）里已经没有了，只存在于设备的
libdrm 2.4.0 里。所以：

* `BR2_TARGET_LDFLAGS="-Wl,--allow-shlib-undefined"` —— 链接期不追究共享库的未解析符号；
* `BR2_PACKAGE_LIBDRM=y` + `P5_GPU_DEPENDENCIES = libdrm wayland` —— 让链接器能打开
  这两个库（否则报 `undefined reference to wl_*`）；
* `tools/pack.sh` 把 `libdrm*` / `libwayland-*` **排除在 tarball 之外** —— 我们的新版
  libdrm 覆盖到设备上会让 libmali 找不到 `drmOpen` 而直接起不来。

## 产物

```
dist/wpe-p5-2.32.3-br2021.08-YYYYMMDD-<sha>.tar.gz
  wpe-p5/
    runtime/lib/…        运行期需要的 .so（已排除设备自带的 glibc 核心库）
    sysroot/…            头文件 + .pc + staging .so，给后续原生模块复用
    manifest.json        版本 / 构建信息 / 每个文件的 sha256
```

`runtime/` 里的东西**不包含** `libc.so.6` 一族，也不包含 `libmali.so.1`
——设备上都有，覆盖只会把固件搞坏。

---

## 构建结果（已验证）

### 用设备同款工具链（现主线）

run **49269453511**（commit `775c62f`，`toolchain=device`）**全绿**，产物
[`v2.32.3-p5-device`](https://github.com/jwbb903/wpe-webkit-p5/releases/tag/v2.32.3-p5-device)：
`wpe-p5-2.32.3-br2021.08-20261214-775c62f.tar.gz`（171,889,624 B）。

| 项 | CI 自报 |
|---|---|
| gcc | `aarch64-buildroot-linux-gnu-gcc (Buildroot 2019.08.3) 9.1.0` |
| glibc | `GNU C Library (Buildroot) stable release version 2.29` |
| libstdc++ | 最高 **GLIBCXX_3.4.26**（设备 3.4.28）|
| ABI 门禁 | 139 个 `.so`，越界 **0**，DT_NEEDED 缺失 **0** |

构建约 **2 小时**（gcc/glibc 不重复编 —— 工具链在另一个 release 里）。

### 用 Bootlin 预编译工具链（退路，已验证）

run **49153712648**，全程 **23 分 10 秒**
（`BR2_CCACHE=y` + dl/ccache 缓存命中；首次冷编 109 分钟），产物
`wpe-p5-2.32.3-br2021.08-20261213-6ee2019`（artifact 167,949,773 B），已发布为
[`v2.32.3-p5`](https://github.com/jwbb903/wpe-webkit-p5/releases/tag/v2.32.3-p5)。
（更早的 run 49148475197 的 tar.gz 171,632,635 B，sha256
`703e43e3530057688540042c474162d1a330b5c7ef836225d79e8cebcac3ff0d`，已下载校验过。）

ABI 门禁全绿（`abi-report-*` artifact 里有原始报告）：

```
==> 门禁 1：GLIBC 符号上限 (2.29)
  检查 139 个 .so，越界 0 个
==> 门禁 2：必需运行库存在
  OK  libgcc_s.so.1
  OK  libstdc++.so.6
  OK  libWPEWebKit-1.0.so.3
  OK  libWPEBackend-fdo-1.0.so.1
==> 门禁 3：DT_NEEDED 闭包
  缺失 0 个
```

即：**139 个库全部只需 GLIBC ≤ 2.29**，与设备的 glibc 2.29 对齐。
之前那次唯一越界的两个文件是工具链自带的 `lib/libc-2.30.so`、`lib/libpthread-2.30.so`
——它们本来就不进 tarball（设备自带 2.29），门禁现在会跳过它们。

### 产物实测（artifact 已下载、sha256 校验通过、ELF 逐项检查）

| 项 | 实测值 |
|---|---|
| `runtime/` | **189 个条目、137 MB** |
| `sysroot/` | 200 个条目（含头文件与 .pc，供后续原生模块链接用） |
| `libWPEWebKit-1.0.so.3.15.2` | 53,806,064 B，ELF 64-bit LSB aarch64 |
| 它的 `DT_NEEDED` | **44 个**，全部能在 `runtime/` 里找到 |
| 最高 GLIBC 符号 | **2.29**（设备正好 2.29） |
| 最高 GLIBCXX 符号 | **3.4.22**（设备 3.4.28，有富余） |
| `libWPEBackend-fdo-1.0.so.1.8.3` | 75,768 B |
| `libstdc++.so.6.0.25` / `libgcc_s.so.1` | 1,333,872 / 75,936 B（自带，不依赖设备的）|
| `usr/libexec/wpe-webkit-1.0/` | `WPEWebProcess`、`WPENetworkProcess` 都在 |
| `usr/share/fonts` | 9.3 MB（dejavu） |
| 最大三个文件 | `libWPEWebKit` 51.3 MB、`libicudata` 27.3 MB、`libavcodec` 10.7 MB |

`runtime/` 里已经**没有任何 glibc 2.30 的文件**（`libc-2.30.so`、`libnss_*`、`ld-2.30.so`
全部被 pack.sh 排掉），不会误覆盖设备的 2.29。`tools/pack.sh` 打完包会**自检**：
一旦 `runtime/` 里出现 `*2.30*` / `ld-linux-*` / `libnss_*`，或缺
`libWPEWebKit-1.0.so.3` / `libWPEBackend-fdo-1.0.so.1` / `WPEWebProcess` / `WPENetworkProcess`
等关键文件，直接 fail（不会静默产出一个坏包）。

两点注意：

* `DT_NEEDED` 最后一项是 `ld-linux-aarch64.so.1`，而 `runtime/` **不带**它
  （带了就会覆盖设备的动态链接器）。上机前要确认设备 `/lib/ld-linux-aarch64.so.1` 存在
  —— glibc 2.29 的 rootfs 一定有，但这是唯一没法在 CI 里验证的前提。
* `usr/share/glib-2.0/schemas/` **没有生成** —— 这套 Buildroot 配置不产出
  `gschemas.compiled`。只影响 GSettings，WPE 核心不依赖。

### 产物里有什么

| 路径 | 内容 |
|---|---|
| `runtime/usr/lib/` | `libWPEWebKit-1.0.so.3.15.2`（注意 ABI 是 **3**，不是 1）、`libWPEBackend-fdo-1.0.so.1`、glib/gio/gobject、gstreamer + 插件、libepoxy、libsoup、libgcrypt 等 |
| `runtime/usr/libexec/wpe-webkit-1.0/` | `WPEWebProcess`、`WPENetworkProcess` |
| `runtime/usr/share/fonts/dejavu/` | 字体（不装的话网页全是豆腐块） |
| `runtime/usr/share/glib-2.0/schemas/` | `gschemas.compiled`，GSettings 运行时需要 |
| `sysroot/` | headers + `.pc` + staging `.so`，给后续原生模块复用 |
| `manifest.json` | 每个文件的 sha256 |

**不含**：`libc.so.6` 一族、`libmali.so.1` / `libgbm.so.1` / `libdrm.so.2` /
`libwayland-*` —— 这些设备固件里都有，覆盖只会把机器搞坏。

### 关于 GBM

设备上的 `libgbm.so.1` 只有 3 个导出（`gbm_bo_create` / `gbm_format_get_name` /
`gbm_surface_create`），**没有 `gbm_create_device`**。所以走不了标准的
「`gbm_create_device()` → `eglGetPlatformDisplayEXT(EGL_PLATFORM_GBM_KHR)`」路径。
`libmali.so.1` 本身导出 `eglGetPlatformDisplayEXT`，下一步要在真机上确认
能不能用 `EGL_PLATFORM_WAYLAND_KHR` 或者别的平台类型拿到 display。

### 怎么拿到产物

GitHub → Actions → 选一次成功的 run → 页面底部 Artifacts → 下
`wpe-p5-<version>`。里面是 `.tar.gz` + `.sha256` + `listing.txt`（文件清单）。

下载 168 MB 大约 20 分钟（实测 ~250 KB/s，中途可能断，`curl -C -` 续传会把
文件拼坏——断了就从头拉）。CI 另外会传一份 `abi-report-<run_id>`（几百字节），
想看门禁结论只需要它。

---

## 怎么把它装到笔上（未在真机验证）

原则：**不要往 `/usr/lib` 写**。固件里那套 glibc 2.29 / libmali / libdrm 是配套的，
覆盖任何一个都可能把机器弄成砖。全部放 `/userdisk`，用 `LD_LIBRARY_PATH` 抢优先级。

```sh
# 主机 → 设备
scp -P <port> -r wpe-p5/runtime root@<pen>:/userdisk/wpe-runtime

# 设备上
mkdir -p /userdisk/wpe/lib
cp -a /userdisk/wpe-runtime/usr/lib/.  /userdisk/wpe/lib/
cp -a /userdisk/wpe-runtime/lib/.     /userdisk/wpe/lib/
cp -a /userdisk/wpe-runtime/usr/libexec /userdisk/wpe/

# 启动任何用它的程序时：
export LD_LIBRARY_PATH=/userdisk/wpe/lib
```

两个必须知道的细节：

* 设备上的 `/usr/lib/libEGL.so.1` 只有 5.7 KB、**导出 0 个 EGL 符号**，真正实现在
  `libmali.so.1`。如果某个程序 `dlopen("libEGL.so.1")` 后拿不到符号，就在部署目录里补一个
  `ln -sf /usr/lib/libmali.so.1 /userdisk/wpe/lib/libEGL.so.1`（同理 `libGLESv2.so.2`）。
* `WPEWebProcess` 是 WebKit 的子进程，它需要能找到同一个 `LD_LIBRARY_PATH`；
  另外 `WEBKIT_EXEC_PATH` 指向 `usr/libexec/wpe-webkit-1.0`。

**还差一个宿主程序**：这份 tarball 只是库。要真在屏幕上看到网页，得自己写一个
`wpebackend-fdo` 宿主（拿 EGLDisplay → `wpe_fdo_initialize_for_egl_display()` →
建 view backend → 把 EGLImage 上屏）。这一段不在本仓库范围内。

---

## 本地复现（可选，本机 2 GB 内存跑不动，只适合调试配置）

```sh
git clone --depth 1 -b 2021.08 https://github.com/buildroot/buildroot.git buildroot
P5_HOST=… P5_PASS=… bash tools/fetch-vendor.sh br2-external/package/p5-gpu/files
make -C buildroot O="$PWD/output" BR2_EXTERNAL="$PWD/br2-external" \
     BR2_DEFCONFIG="$PWD/configs/wpe_p5_defconfig" defconfig
make -C buildroot O="$PWD/output" BR2_EXTERNAL="$PWD/br2-external" -j3
bash tools/check-abi.sh output/target
bash tools/pack.sh
```

---

## 已知风险 / 下一步

* **一次构建 42 分钟**（ccache + dl 缓存命中）；首次冷编 109 分钟。
  ccache 缓存键是 `ccache-<CACHE_EPOCH>-<BUILDROOT_TAG>-…`，容量上限 3 GB。
* 改了 `br2-external` 里**已经编过的包**的选项后，需要把工作流里的
  `CACHE_EPOCH` +1，否则 ccache 会继续用旧的编译结果（Buildroot 自己的 stamp
  也会认为包已构建）。
* 关掉多媒体（gstreamer + ffmpeg，约 25 分钟）可以手动触发时把
  `multimedia` 设为 `false`，工作流会 sed 掉 defconfig 里那两行。
* 这份产物**只是运行库**。要让词典笔真正显示网页，还需要一个原生模块：
  拿 `EGLDisplay`（`eglGetPlatformDisplayEXT(EGL_PLATFORM_GBM_KHR, gbm_dev, …)`）→
  `wpe_fdo_initialize_for_egl_display()` → 建 `wpe_view_backend` → 把 EGLImage
  画到 GBM surface → `drmModePageFlip`。
* **已经能确认的两个坑**（从设备二进制静态分析得出，构建本身不受影响）：
  1. `libmali.so.1` **没有导出 `eglGetPlatformDisplayEXT`，也没有 `eglGetPlatformDisplay`**
     （只有 `eglGetProcAddress` / `eglQueryString`）。也就是说 `EGL_PLATFORM_GBM_KHR`
     这条路走不通，WPE-FDO 默认的 GBM 后端拿不到 display。
  2. `libgbm.so.1` 只导出 3 个函数，**没有 `gbm_create_device`**，GBM 设备都建不起来。
  → 真机渲染大概率要绕开 WPE-FDO 的 GBM 后端：自己 `eglGetDisplay(EGL_DEFAULT_DISPLAY)`
    拿到平台默认 display，再把 EGLImage 直接交给平台的 DRM/KMS 通路。这一段还没写。
* **libdrm 版本落差是最大的未知数**：设备是 2.4.0（DRI1 时代），WebKit/WPE-FDO
  是按 2.4.107 编的。如果 WPE-FDO 用到设备 libdrm 里没有的符号，运行期才会炸。
* 沙盒（bubblewrap + xdg-dbus-proxy）已关闭：设备上没有 bwrap，也没有
  可用的 systemd/dbus 环境。

---

## 许可 / License

| 范围 | 许可 |
|---|---|
| 作者原创（`br2-external/` 的包定义、`tools/`、`.github/workflows/`、`configs/`、文档） | **MIT** — 见 `LICENSE` |
| `br2-external/package/p5-gpu/files/lib/libmali.so.1` | **Arm Limited 专有**，非作者所有，不可再授权 |
| `br2-external/package/p5-gpu/files/lib/libgbm.so.1` | 设备厂商专有 |
| `br2-external/package/p5-gpu/files/include/**` | The Khronos Group（Apache-2.0 / MIT）、Mesa（MIT） |
| 构建产物中的 LGPL 组件（WPE WebKit / cairo / GStreamer / FFmpeg…） | LGPL-2.1-or-later，最终用户权利不受本仓库附加条款限制 |

**附加条款（摘要，全文在 `LICENSE` 末尾）**：除 MIT 覆盖的作者原创部分外，
**未经作者书面授权禁止**将本仓库或其产物用于商业产品/商业服务、公开再分发
（含 release 附件）、或提供收费的托管构建服务；同时禁止移除版权标识。
授权联系：https://github.com/jwbb903

第三方组件的完整清单见 `NOTICE.md`（含版本、许可、以及再分发 LGPL 二进制时应尽的源码提供义务）。
