#
#  DYYY
#
#  Copyright (c) 2024 huami. All rights reserved.
#  Channel: @huamidev
#  Created on: 2024/10/04
#
# 本地配置文件（可选）
-include Makefile.local

TARGET = iphone:clang:15.5:14.0
ARCHS = arm64 arm64e

#export THEOS=/Users/huami/theos
#export THEOS_PACKAGE_SCHEME=roothide

# 根据参数选择打包方案
ifeq ($(SCHEME),roothide)
    export THEOS_PACKAGE_SCHEME = roothide
else ifeq ($(SCHEME),rootless)
    export THEOS_PACKAGE_SCHEME = rootless
endif

# 在GitHub Actions中运行时的特殊配置
ifeq ($(GITHUB_ACTIONS),true)
    export INSTALL = 0
    export FINALPACKAGE = 1
endif

export DEBUG = 0
export FINALPACKAGE = 1
INSTALL_TARGET_PROCESSES = Aweme

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = DYYY

DYYY_FILES = DYYYFullscreenCoordinator.m DYYYCommentBlurCoordinator.m DYYYFullscreenGeometry.m DYYY.xm DYYYFloatClearButton.xm DYYYFloatSpeedButton.m DYYYSettings.xm DYYYABTestHook.xm DYYYLongPressPanel.xm DYYYSettingsHelper.m DYYYImagePickerDelegate.m DYYYBackupPickerDelegate.m DYYYSettingViewController.m DYYYBottomAlertView.m DYYYCustomInputView.m DYYYOptionsSelectionView.m DYYYIconOptionsDialogView.m DYYYAboutDialogView.m DYYYKeywordListView.m DYYYFilterSettingsView.m DYYYConfirmCloseView.m DYYYToast.m DYYYManager.m DYYYUtils.m CityManager.m AWMSafeDispatchTimer.m
DYYY_FILES += DYYYRotationTrace.m DYYYRotationTraceStore.c
DYYY_FILES += DYYYPreviewPathTrace.m DYYYPreviewPathStore.c
DYYY_FILES += DYYYDownloadScheduler.m
DYYY_FILES += DYYYCommentPlaybackCoordinator.m DYYYCommentPlaybackHooks.xm
DYYY_FILES += DYYYFloatingButtonCoordinator.m
DYYY_FILES += DYYYLoginBypassManager.m DYYYLoginRepairHooks.m DYYYPrivacyRecordUploadGuard.m DYYYHideMessageAndMinePageHooks.m DYYYExactInteractionCountHooks.m DYYYRuntimeHookInstaller.m DYYYFeatureUI.m DYYYLoginBypassHooks.xm DYYYPrivacyHooks.xm DYYYFeatureHooks.xm
DYYY_CFLAGS = -fobjc-arc -w -fvisibility=hidden -DDYYY_STRIP_LOGS=1 -DDYYY_DISABLE_DIAGNOSTICS=1 -include DYYYRelease.h
ifeq ($(DYYY_LIVE_PREVIEW_DIAGNOSTICS),1)
DYYY_FILES += DYYYCarrierEvidenceStore.c
DYYY_CFLAGS += -DDYYY_LIVE_PREVIEW_DIAGNOSTICS=1
endif
DYYY_LDFLAGS = -weak_framework AVFAudio -Wl,-x -Wl,-dead_strip
DYYY_FRAMEWORKS = CoreAudio
CXXFLAGS += -std=c++11
CCFLAGS += -std=c++11
DYYY_LOGOS_DEFAULT_GENERATOR = internal

export THEOS_STRICT_LOGOS=0
export ERROR_ON_WARNINGS=0
export LOGOS_DEFAULT_GENERATOR=internal

include $(THEOS_MAKE_PATH)/tweak.mk

ifeq ($(shell whoami),huami)
    THEOS_DEVICE_IP = 192.168.31.227
else
    THEOS_DEVICE_IP = 192.168.15.201
endif
THEOS_DEVICE_PORT = 22

# 清理 packages 目录
clean::
	@echo -e "\033[31m==>\033[0m Cleaning packages…"
	@rm -rf .theos packages

# 编译并自动安装
after-package::
	@echo -e "\033[32m==>\033[0m Packaging complete."
	@if [ "$(GITHUB_ACTIONS)" != "true" ] && [ "$(INSTALL)" = "1" ]; then \
        DEB_FILE=$$(ls -t packages/*.deb | head -1); \
        PACKAGE_NAME=$$(basename "$$DEB_FILE" | cut -d'_' -f1); \
        echo -e "\033[34m==>\033[0m Installing $$PACKAGE_NAME to device…"; \
        ssh root@$(THEOS_DEVICE_IP) "rm -rf /tmp/$${PACKAGE_NAME}.deb"; \
        scp "$$DEB_FILE" root@$(THEOS_DEVICE_IP):/tmp/$${PACKAGE_NAME}.deb; \
        ssh root@$(THEOS_DEVICE_IP) "dpkg -i --force-overwrite /tmp/$${PACKAGE_NAME}.deb && rm -f /tmp/$${PACKAGE_NAME}.deb"; \
	else \
        echo -e "\033[33m==>\033[0m Skipping installation (GitHub Actions environment or INSTALL!=1)"; \
	fi

# niubi: 每个 scheme 的 dylib 直接放进仓库 packages/，供 TrollFools 注入
after-package::
	@mkdir -p ../../packages
	@cp -f "$(THEOS_OBJ_DIR)/DYYY.dylib" "../../packages/DYYY-$(THEOS_PACKAGE_BASE_VERSION)-$(THEOS_PACKAGE_SCHEME).dylib" && echo "==> packages/DYYY-$(THEOS_PACKAGE_SCHEME).dylib"
