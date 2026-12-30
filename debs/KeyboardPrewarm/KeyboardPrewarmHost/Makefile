include ../KeyboardPrewarmBuild.mk
include $(THEOS)/makefiles/common.mk
TWEAK_NAME = KeyboardPrewarmHost
KeyboardPrewarmHost_FILES = KeyboardPrewarmHost.xm
KeyboardPrewarmHost_CFLAGS = $(KPW_FLAGS) -I../Sources -I../Headers
KeyboardPrewarmHost_LDFLAGS = $(KPW_LINK)
KeyboardPrewarmHost_FRAMEWORKS = UIKit Foundation CoreFoundation
include $(THEOS_MAKE_PATH)/tweak.mk
