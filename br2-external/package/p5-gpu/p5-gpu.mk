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
P5_GPU_INSTALL_STAGING = YES
P5_GPU_INSTALL_TARGET = NO
P5_GPU_LICENSE = Proprietary
P5_GPU_REDISTRIBUTE = NO

# 厂商闭源库；没有源码可打补丁
P5_GPU_IGNORE_CVES = y

P5_GPU_LIBS = libmali.so.1 libgbm.so.1

# 这些软链是链接期的关键：
#   libmali.so   -> libmali.so.1   给 -lmali 用
#   libEGL.so    -> libmali.so.1   给 find_library(EGL) / -lEGL 用
#   libGLESv2.so -> libmali.so.1   给 -lGLESv2 用
# 链接器会把 DT_NEEDED 记成目标文件的 SONAME，也就是 libmali.so.1，
# 而不是软链名 —— 这正是我们想要的（设备上有 libmali.so.1）。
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
