include ../KeyboardPrewarmBuild.mk
include $(THEOS)/makefiles/common.mk
TOOL_NAME = kpw-diagnose
kpw-diagnose_FILES = KeyboardPrewarmDiagnostic.m ../Sources/KeyboardPrewarmConfig.m ../Sources/KeyboardPrewarmJournal.m
kpw-diagnose_CFLAGS = $(KPW_FLAGS) -I../Sources -I../Headers
kpw-diagnose_LDFLAGS = $(KPW_LINK)
kpw-diagnose_FRAMEWORKS = Foundation CoreFoundation
kpw-diagnose_INSTALL_PATH = /usr/bin
include $(THEOS_MAKE_PATH)/tool.mk
