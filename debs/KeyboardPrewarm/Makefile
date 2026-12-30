include KeyboardPrewarmBuild.mk
include $(THEOS)/makefiles/common.mk
TWEAK_NAME = KeyboardPrewarm
KeyboardPrewarm_FILES = Hooks/KeyboardPrewarmMain.xm $(wildcard Sources/*.m)
KeyboardPrewarm_CFLAGS = $(KPW_FLAGS) -I./Sources -I./Headers
KeyboardPrewarm_LDFLAGS = $(KPW_LINK)
KeyboardPrewarm_FRAMEWORKS = UIKit Foundation CoreFoundation
include $(THEOS_MAKE_PATH)/tweak.mk
SUBPROJECTS += KeyboardPrewarmPrefs Diagnostic KeyboardPrewarmKeyboardTrace
SUBPROJECTS += KeyboardPrewarmHost
include $(THEOS_MAKE_PATH)/aggregate.mk
