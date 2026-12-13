# wpe-p5

在 **GitHub Actions 上**为 p5 词典笔（Rockchip + Mali-G52，glibc 2.29）交叉编译
**WPE WebKit 2.32.3** 及整套依赖，产出一个可部署的运行时 tarball。

构建机上不需要任何本地文件：Buildroot 源码、工具链、Khronos 头文件全部在 runner 上
下载，唯一从外部进来的是**设备上的厂商 GPU 二进制**，由 CI 通过 SSH 直接从设备读走。

---

## 为什么是这套组合

这些数字都是**在设备上实测**出来的，不是猜的。改任何一条之前先重测：

| 项 | 设备实际情况 | 对构建的硬约束 |
|---|---|---|
| glibc | `2.29 (max)` | 工具链 glibc 不能高于 2.30，否则符号版本对不上 |
| libstdc++ | `GLIBCXX_3.4.28` | 工具链 gcc ≤ 10.3 |
| libgcc_s | **不存在** | 产物必须自带 `libgcc_s.so.1` |
| EGL | `/usr/lib/libEGL.so.1` 只有 5.7 KB，**导出 0 个符号**，`DT_NEEDED libmali.so.1` | 必须直接链 `libmali.so.1` |
| 真实 GL 实现 | `/usr/lib/libmali.so.1`，18 MB，导出 `eglGetDisplay` / `eglGetPlatformDisplayEXT` / `glGetString` | 链接期把它当 `-lEGL` / `-lGLESv2` |
| GBM | `/usr/lib/libgbm.so.1`，导出 `gbm_surface_create` / `gbm_bo_create` | `gbm.pc` 指向它 |
| CPU | Cortex-A55 | 用 `cortex_a53` 调优（A55 是 A53 的超集，指令兼容） |

所以工具链选 **Bootlin `aarch64--glibc--stable-2020.02-2`**
（gcc 8.4.0 / binutils 2.32 / glibc 2.30 / kernel headers 4.4）：

* glibc 2.30 只比设备高一个版本，新增符号（`gettid`、`getdents64`、
  `pthread_cond_clockwait`…）libstdc++（gcc 8.4）**不会引用**，产物需求仍 ≤ 2.29；
* gcc 8.4 满足 WebKit 2.32 的「GCC ≥ 8」要求；
* 是预编译的，CI 不用花 25 分钟编 gcc/glibc。

这条推理不是靠信念——`tools/check-abi.sh` 在构建后逐个 `.so` 扫 `GLIBC_2.x`
符号版本，超 2.29 直接 fail。

---

## 目录

```
.github/workflows/build.yml      唯一的工作流（手动触发 / push 到 main 触发）
configs/wpe_p5_defconfig         唯一的配置事实源
br2-external/                    BR2_EXTERNAL 树
  package/p5-gpu/                厂商 GPU 二进制 + Khronos 头 + pkgconfig
    files/pkgconfig/*.pc         手写，进仓库
    files/lib/*.so.*             CI 从设备抓，不进仓库
    files/include/               CI 从 Khronos 抓，不进仓库
tools/
  fetch-vendor.sh                从设备抓 libmali/libgbm + 从公网抓头文件
  check-vendor.sh                校验抓下来的东西是不是真的 ELF / 有没有导出符号
  check-abi.sh                   ABI 门禁：GLIBC 符号上限 + DT_NEEDED 闭包
  pack.sh                        打包 runtime/ + sysroot/ + manifest.json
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
5. **SSH 到设备**抓 `/usr/lib/libmali.so.1`、`libgbm.so.1`，从 Khronos 抓 EGL/GLES 头
6. 校验厂商文件（ELF / AArch64 / 导出符号 / 头文件齐全）
7. `make defconfig` + **断言关键 kconfig 符号真的生效**
   （kconfig 会静默丢弃依赖不满足的选项，不检查的话 wpewebkit 会被无声跳过）
8. `make -j3`（4 核 16 GB，`-j3` 是稳的）
9. 打印工具链实况（gcc 版本 / glibc 版本 / libstdc++ 最高符号）
10. ABI 门禁
11. 打包 + 上传 artifact

失败时会把 `build.log` 和 `output/.config` 一起传上来，并在 job summary 里贴最后 60 行。

---

## 配置（必须做一次）

在仓库 **Settings → Secrets and variables → Actions** 里加：

| Secret | 说明 |
|---|---|
| `P5_HOST` | 设备地址 |
| `P5_PORT` | SSH 端口（可选，默认 22） |
| `P5_USER` | 用户名（可选，默认 `root`） |
| `P5_PASS` | 密码 |

缺 `P5_HOST` / `P5_PASS` 时工作流会在抓厂商库那一步直接报错退出。

> 厂商库每跑一次就抓一次（约 28 MB）。设备不可达时可以先手动把
> `libmali.so.1` / `libgbm.so.1` 放到 `br2-external/package/p5-gpu/files/lib/`
> 再提交——`.gitignore` 挡住了它们，需要 `git add -f`。

---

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

* **首次构建 ~2.5–3 小时**；之后靠 ccache 大约 40–60 分钟。ccache 上限 3 GB，
  超出会被 LRU 挤掉，命中率下降但不会失败。
* 改了 `br2-external` 里**已经编过的包**的选项后，需要把工作流里的
  `CACHE_EPOCH` +1，否则 ccache 会继续用旧的编译结果（Buildroot 自己的 stamp
  也会认为包已构建）。
* 关掉多媒体（gstreamer + ffmpeg，约 25 分钟）可以手动触发时把
  `multimedia` 设为 `false`，工作流会 sed 掉 defconfig 里那两行。
* 这份产物**只是运行库**。要让词典笔真正显示网页，还需要一个原生模块：
  拿 `EGLDisplay`（`eglGetPlatformDisplayEXT(EGL_PLATFORM_GBM_KHR, gbm_dev, …)`）→
  `wpe_fdo_initialize_for_egl_display()` → 建 `wpe_view_backend` → 把 EGLImage
  画到 GBM surface → `drmModePageFlip`。
  这条路是否通取决于 `libmali.so.1` 是否真的支持 `EGL_PLATFORM_GBM_KHR`，
  **尚未在真机验证**。
* 沙盒（bubblewrap + xdg-dbus-proxy）已关闭：设备上没有 bwrap，也没有
  可用的 systemd/dbus 环境。
