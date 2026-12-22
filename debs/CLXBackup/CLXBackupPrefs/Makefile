include ../CLXBackupBuild.mk
include $(THEOS)/makefiles/common.mk

BUNDLE_NAME = CLXBackupPrefs
CLXBackupPrefs_FILES = CLXBackupRootListController.m CLXBackupSettingsBackupService.m
CLXBackupPrefs_CFLAGS = -fobjc-arc -Os -fvisibility=hidden
CLXBackupPrefs_RESOURCE_FILES = Resources/icon.png Resources/icon@2x.png Resources/icon@3x.png
CLXBackupPrefs_FRAMEWORKS = UIKit Foundation CoreFoundation Security UniformTypeIdentifiers
CLXBackupPrefs_PRIVATE_FRAMEWORKS = Preferences
CLXBackupPrefs_INSTALL_PATH = /Library/PreferenceBundles
CLXBackupPrefs_LDFLAGS = -Wl,-x -Wl,-dead_strip -Wl,-S
include $(THEOS_MAKE_PATH)/bundle.mk
