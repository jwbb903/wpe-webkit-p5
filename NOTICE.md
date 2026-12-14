# 第三方组件与许可声明 · Third-Party Notices

本仓库自身代码以 MIT 授权（见 `LICENSE`），并附「非作者授权禁止使用」条款。
下面列出仓库内**不属于作者**的文件及其许可，全部保留原始声明，未作修改。

## 1. 随仓库分发的二进制 / 头文件

### Arm Mali 用户态驱动（专有）

| 文件 | 说明 |
|---|---|
| `br2-external/package/p5-gpu/files/lib/libmali.so.1` | 18,007,136 B，ARM aarch64 ELF，从设备 `/usr/lib/libmali.so.1.9.0` 提取 |

版权归 **Arm Limited**。这是闭源二进制，**不适用任何开源许可**，作者无权再分发或再授权。
提取它仅用于在链接期满足 `-lEGL` / `-lGLESv2` 的符号需求。
如果你要 fork 本仓库，请自行评估该文件的再分发风险，或改用你自己的驱动副本。

### 设备厂商 GBM 库（专有）

| 文件 | 说明 |
|---|---|
| `br2-external/package/p5-gpu/files/lib/libgbm.so.1` | 9,936 B，从设备 `/usr/lib/libgbm.so.1` 提取 |

设备厂商构建产物，随设备固件分发；同样不适用开源许可。

### Khronos 头文件

| 目录 | 许可 |
|---|---|
| `br2-external/package/p5-gpu/files/include/EGL/` | Apache-2.0（`egl.h` 标注 `SPDX-License-Identifier: Apache-2.0`） |
| `br2-external/package/p5-gpu/files/include/GLES2/`, `GLES3/` | MIT（`gl2.h` 标注 `SPDX-License-Identifier: MIT`） |
| `br2-external/package/p5-gpu/files/include/KHR/khrplatform.h` | MIT 风格（Khronos 自定义） |
| `br2-external/package/p5-gpu/files/include/gbm.h` | MIT（Mesa 项目） |

版权归 **The Khronos Group Inc.** / **Mesa 3D 贡献者**，原始声明逐字保留在每个文件头部。

## 2. 构建期下载、不随仓库分发的组件

这些由 CI 在运行时下载，仓库中不含其源码：

| 组件 | 版本 | 许可 |
|---|---|---|
| Buildroot | 2021.08（WPE 构建）/ 2019.08.3（工具链构建） | GPL-2.0-or-later |
| WPE WebKit | 2.32.3 | LGPL-2.1-or-later + BSD-2-Clause |
| wpebackend-fdo | 1.10.0 | MIT |
| libwpe | 1.10.1 | MIT |
| cairo | 1.16.0 | LGPL-2.1 / MPL-1.1 |
| HarfBuzz | 2.8.2 | MIT |
| ICU | 69.1 | Unicode License |
| GStreamer | 1.18.x | LGPL-2.1-or-later |
| FFmpeg | 4.4 | LGPL-2.1-or-later（构建时未启用 GPL 组件） |
| glib / glib-networking / libsoup | 2.68.2 / 2.66.0 / 2.72.0 | LGPL-2.1-or-later |
| libgcrypt | 1.8.8 | LGPL-2.1-or-later |
| sqlite | 3.35.5 | Public Domain |
| libxml2 / libxslt | 2.9.12 / 1.1.34 | MIT |
| Bootlin 工具链 | aarch64--glibc--stable-2020.02-2 | 由 gcc（GPL-3.0-or-later，含运行时例外）+ glibc（LGPL-2.1-or-later）组成 |

**注意**：本仓库的产物 tarball（`runtime/`）包含上述 LGPL 组件的二进制。
若你再分发该 tarball，需按 LGPL-2.1 §6 提供对应的源码获取方式
（即本仓库的 workflow：`build.yml` + `wpe_p5_defconfig`，以及 Buildroot 的
`make legal-info` 输出）。`LICENSE` 第 3 条的「禁止再分发」**不能覆盖**
LGPL/GPL 赋予最终用户的权利 —— 冲突时以第三方许可为准。

## 3. 上游补丁

| 文件 | 来源 |
|---|---|
| `br2-external/patches/libglib2/2.68.2/0001-gspawn-close_range-3-args.patch` | 作者原创（把 `close_range(3)` 改成设备内核可用的写法），MIT |

## 4. 引用与致谢

* Buildroot — https://buildroot.org
* WebKit/WPE — https://wpewebkit.org
* Bootlin toolchains — https://toolchains.bootlin.com
* Khronos Group — https://www.khronos.org/registry/
