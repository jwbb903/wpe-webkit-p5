# WPE WebKit 2.32.3 for p5

给 **有道词典笔 p5**（Rockchip RK3566，aarch64，glibc 2.29）交叉编译的 WPE WebKit 运行时。
整个构建在 GitHub Actions 上完成，产物可直接下载。

## 里面是什么

`wpe-p5-<version>.tar.gz` 解包后两棵树：

| 目录 | 内容 | 用途 |
|---|---|---|
| `runtime/` | `libWPEWebKit-1.0.so.3.15.2`、`libWPEBackend-fdo-1.0.so.1.8.3`、`libwpe-1.0.so.1.5.2`、WebKit 的整套依赖（cairo/harfbuzz/icu/gstreamer/…）、`libstdc++.so.6`、`libgcc_s.so.1`、`usr/libexec/wpe-webkit-1.0/{WPEWebProcess,WPENetworkProcess}`、dejavu 字体（具体条目数与体积见 `listing.txt`）| 拷到设备上跑 |
| `sysroot/` | 头文件 + `.pc` + 库 | 给后续原生模块编译链接用 |

外加 `manifest.json`（每个文件的 sha256）、`listing.txt`（清单）。

## 已验证的兼容性

具体数字不写死在这里 —— 每次发布都会把 **CI 自报的构建实况**（gcc / glibc /
libstdc++ 最高符号 / 内核头 / commit / run）拼在本文末尾的「构建实况」段。
只有下列不变量是固定的：

| 项 | 值 |
|---|---|
| `libWPEWebKit-1.0.so.3.15.2` | ELF 64-bit LSB aarch64，约 53 MB |
| 最高 `GLIBC_*` 符号 | ≤ **2.29**（设备是 glibc 2.29） |
| 最高 `GLIBCXX_*` 符号 | ≤ **3.4.28**（设备是 3.4.28） |
| `DT_NEEDED` 闭包 | 缺失 **0**（门禁 3） |
| ABI 门禁 | 139 个 `.so`，越界 **0**（门禁 1） |
| `runtime/` 里的 glibc 自身 | glibc 本体、`ld-2.3x.so`、`libnss_*` 全部排除，不会覆盖设备的 2.29 |

工具链有两个选项（见 README「工具链」一节）：`device`（自编 gcc 9.1 / glibc 2.29）
与 `bootlin`（预编译 gcc 8.4 / glibc 2.30）。
Buildroot 2021.08，`wpewebkit 2.32.3` + `wpebackend-fdo 1.10.0` + `libwpe 1.10.1`，`BR2_CCACHE=y`。

## 怎么装（未在真机验证）

**不要往 `/usr/lib` 写。** 固件里那套 glibc 2.29 / libmali / libdrm 是配套的，覆盖任何一个都可能变砖。

```sh
scp -P <port> -r runtime root@<pen>:/userdisk/wpe-runtime
# 设备上
mkdir -p /userdisk/wpe/lib
cp -a /userdisk/wpe-runtime/usr/lib/. /userdisk/wpe/lib/
cp -a /userdisk/wpe-runtime/lib/.     /userdisk/wpe/lib/
cp -a /userdisk/wpe-runtime/usr/libexec /userdisk/wpe/
export LD_LIBRARY_PATH=/userdisk/wpe/lib
```

两个注意点：

* 设备上 `/usr/lib/libEGL.so.1` 只有 5.7 KB、**导出 0 个 EGL 符号**，真实现在 `libmali.so.1`。
  程序若 `dlopen("libEGL.so.1")` 后拿不到符号，补一个软链：
  `ln -sf /usr/lib/libmali.so.1 /userdisk/wpe/lib/libEGL.so.1`（`libGLESv2.so.2` 同理）。
* `libWPEWebKit` 的 `DT_NEEDED` 最后一项是 `ld-linux-aarch64.so.1`，而 `runtime/` 故意不带它
  （带了会覆盖设备的动态链接器）。前提是设备 `/lib/ld-linux-aarch64.so.1` 存在 —— glibc 2.29 的
  rootfs 一定有，但这是唯一没法在 CI 里验证的前提。

## 已知限制

* **这只是一堆库，不是能上屏的浏览器。** 要真看到网页还得自己写 wpebackend-fdo 宿主：
  EGLDisplay → `wpe_fdo_initialize_for_egl_display()` → 建 view backend → 把 EGLImage 上屏。
* `usr/share/glib-2.0/schemas/` 没有生成（这套配置不产出 `gschemas.compiled`），只影响 GSettings。
* 设备的 `libgbm.so.1` 只导出 `gbm_surface_create` / `gbm_bo_create` / `gbm_format_get_name`
  三个函数（没有 `gbm_create_device`），所以走 GBM 后端基本没戏，得走 EGL 直连。
* 全程未在真机跑过。

## 复现

仓库根目录 `README.md` 有完整决策记录；重建只需在 Actions 里手动触发 `build` 工作流
（约 23 分钟，缓存命中时）。
