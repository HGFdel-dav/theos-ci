DEBUG = 0
FINALPACKAGE = 1
THEOS_PACKAGE_SCHEME = roothide
ARCHS = arm64e
TARGET = iphone:clang:15.5:15.0
include $(THEOS)/makefiles/common.mk

TWEAK_NAME = CLXMenu
CLXMenu_FILES = source/CLXMenu.m
CLXMenu_CFLAGS = -fobjc-arc -fvisibility=hidden -DCLXI_STRIP_LOGS=1 -Isource
CLXMenu_LDFLAGS = -Wl,-x -Wl,-dead_strip -Wl,-S
CLXMenu_FRAMEWORKS = Foundation UIKit
CLXMenu_PRIVATE_FRAMEWORKS = Preferences
include $(THEOS_MAKE_PATH)/tweak.mk

BUNDLE_NAME = CLXISettings
CLXISettings_FILES = source/CLXIBackupController.m source/CLXIService.m source/CLXIPaths.m source/CLXIStore.m
CLXISettings_RESOURCE_DIRS = Resources
CLXISettings_INSTALL_PATH = /Library/PreferenceBundles
CLXISettings_FRAMEWORKS = Foundation CoreFoundation Security UIKit UniformTypeIdentifiers
CLXISettings_PRIVATE_FRAMEWORKS = Preferences
CLXISettings_CFLAGS = -fobjc-arc -fvisibility=hidden -DCLXI_STRIP_LOGS=1 -Isource
CLXISettings_LDFLAGS = -Wl,-x -Wl,-dead_strip -Wl,-S
include $(THEOS_MAKE_PATH)/bundle.mk

# Do not allow an extension-only package with the author's ID.
before-package::
	@python3 -B author.py audit "$(THEOS_STAGING_DIR)" "$(COPYLOGX_AUTHOR_DEB)"
