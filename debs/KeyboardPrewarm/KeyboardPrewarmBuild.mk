ifneq ($(GITHUB_ACTIONS),true)
$(error Build only in the approved macOS Actions workflow)
endif
ifneq ($(THEOS_PACKAGE_SCHEME),roothide)
$(error Requires RootHide)
endif
DEBUG = 0
FINALPACKAGE = 1
ARCHS = arm64e
TARGET = iphone:clang:15.5:15.0
SDKVERSION = 15.5
KPW_FLAGS = -fobjc-arc -fvisibility=hidden -DKeyboardPrewarm_STRIP_LOGS=1 -g
KPW_LINK = -Wl,-x -Wl,-dead_strip
