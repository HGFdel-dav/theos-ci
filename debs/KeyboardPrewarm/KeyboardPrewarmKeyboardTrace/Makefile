#include ../KeyboardPrewarmBuild.mk
include $(THEOS)/makefiles/common.mk
TWEAK_NAME = KeyboardPrewarmKeyboardTrace
KeyboardPrewarmKeyboardTrace_FILES = KeyboardPrewarmKeyboardTrace.xm
KeyboardPrewarmKeyboardTrace_CFLAGS = $(KPW_FLAGS) -I../Sources -I../Headers
KeyboardPrewarmKeyboardTrace_LDFLAGS = $(KPW_LINK)
KeyboardPrewarmKeyboardTrace_FRAMEWORKS = UIKit Foundation CoreFoundation
include $(THEOS_MAKE_PATH)/tweak.mk
