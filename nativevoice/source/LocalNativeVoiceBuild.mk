DEBUG ?= 0
FINALPACKAGE ?= 1
# Keep architectures aligned with the package scheme and target device.
ifeq ($(THEOS_PACKAGE_SCHEME),roothide)
ARCHS = arm64e
else ifeq ($(THEOS_PACKAGE_SCHEME),rootless)
ARCHS = arm64
else
ARCHS = arm64 arm64e
endif

# Rootless and Roothide require iOS 15 or newer.
ifneq ($(filter rootless roothide,$(THEOS_PACKAGE_SCHEME)),)
TARGET = iphone:clang:15.5:15.5
else
TARGET = iphone:clang:15.5:15.5
endif
