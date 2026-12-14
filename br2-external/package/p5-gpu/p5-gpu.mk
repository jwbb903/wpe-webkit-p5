# SPDX-License-Identifier: MIT
# Copyright (c) 2026 jwbb903 -- see LICENSE (附加条款: 非作者授权禁止使用)

################################################################################
#
# p5-gpu
#
# 只装 staging（链接用），不装 target（设备固件自带 /usr/lib/libmali.so.1）。
#
################################################################################

P5_GPU_VERSION = 1.0
P5_GPU_SITE = $(BR2_EXTERNAL_WPE_P5_PATH)/package/p5-gpu/files
P5_GPU_SITE_METHOD = local
# libmali 的 DT_NEEDED 里有 libdrm.so.2 / libwayland-*.so.0，先让它们进 staging
P5_GPU_DEPENDENCIES = libdrm wayland
P5_GPU_INSTALL_STAGING = YES
P5_GPU_INSTALL_TARGET = NO
P5_GPU_LICENSE = Proprietary
P5_GPU_REDISTRIBUTE = NO

# 厂商闭源库；没有源码可打补丁
P5_GPU_IGNORE_CVES = y

P5_GPU_LIBS = libmali.so.1 libgbm.so.1

# 链接期的关键：设备上 /usr/lib/libEGL.so.1 只有 5.7 KB、导出 0 个 EGL 符号
# （nm -D 只有 __bss_start 之类），真正的实现在 libmali.so.1（1103 个导出，
# 含 eglGetDisplay / eglCreateImageKHR / glEGLImageTargetTexture2DOES）。
#
# 所以这里把 -lEGL / -lGLESv2 都指向 libmali.so.1。链接器记下的是
# SONAME（libmali.so.1），不是软链名 —— 设备上正好有这个名字。
define P5_GPU_INSTALL_STAGING_CMDS
	$(INSTALL) -d -m 0755 $(STAGING_DIR)/usr/include
	$(INSTALL) -d -m 0755 $(STAGING_DIR)/usr/lib/pkgconfig
	cp -a $(@D)/include/. $(STAGING_DIR)/usr/include/
	$(foreach l,$(P5_GPU_LIBS),$(INSTALL) -D -m 0644 $(@D)/lib/$(l) $(STAGING_DIR)/usr/lib/$(l)$(sep))
	ln -sf libmali.so.1 $(STAGING_DIR)/usr/lib/libmali.so
	ln -sf libmali.so.1 $(STAGING_DIR)/usr/lib/libEGL.so
	ln -sf libmali.so.1 $(STAGING_DIR)/usr/lib/libGLESv2.so
	ln -sf libgbm.so.1  $(STAGING_DIR)/usr/lib/libgbm.so
	$(foreach p,egl glesv2 gbm,$(INSTALL) -D -m 0644 $(@D)/pkgconfig/$(p).pc $(STAGING_DIR)/usr/lib/pkgconfig/$(p).pc$(sep))
endef

$(eval $(generic-package))
