include ../LocalSystemKeyboardUnifierBuild.mk
include $(THEOS)/makefiles/common.mk

BUNDLE_NAME = LocalSystemKeyboardUnifierPrefs
LocalSystemKeyboardUnifierPrefs_FILES = $(wildcard *.m)
LocalSystemKeyboardUnifierPrefs_CFLAGS = -DTHEOS_PACKAGE_SCHEME_ROOTHIDE=1 -fobjc-arc -I../Sources
LocalSystemKeyboardUnifierPrefs_RESOURCE_FILES = Resources/icon.png Resources/icon@2x.png Resources/icon@3x.png
LocalSystemKeyboardUnifierPrefs_FRAMEWORKS = UIKit Foundation CoreFoundation
LocalSystemKeyboardUnifierPrefs_PRIVATE_FRAMEWORKS = Preferences
LocalSystemKeyboardUnifierPrefs_INSTALL_PATH = /Library/PreferenceBundles

include $(THEOS_MAKE_PATH)/bundle.mk
