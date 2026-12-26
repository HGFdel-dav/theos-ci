include ../KeyboardPrewarmBuild.mk
include $(THEOS)/makefiles/common.mk
BUNDLE_NAME = KeyboardPrewarmPrefs
KeyboardPrewarmPrefs_FILES = KeyboardPrewarmRootListController.m ../Sources/KeyboardPrewarmConfig.m ../Sources/KeyboardPrewarmJournal.m
KeyboardPrewarmPrefs_CFLAGS = $(KPW_FLAGS) -I../Sources -I../Headers
KeyboardPrewarmPrefs_LDFLAGS = $(KPW_LINK)
KeyboardPrewarmPrefs_RESOURCE_FILES = Resources/icon.png Resources/icon@2x.png Resources/icon@3x.png Resources/Root.plist
KeyboardPrewarmPrefs_FRAMEWORKS = UIKit Foundation CoreFoundation
KeyboardPrewarmPrefs_PRIVATE_FRAMEWORKS = Preferences
KeyboardPrewarmPrefs_INSTALL_PATH = /Library/PreferenceBundles
include $(THEOS_MAKE_PATH)/bundle.mk
