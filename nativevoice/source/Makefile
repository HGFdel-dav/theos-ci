DEBUG = 0
FINALPACKAGE = 1

# Share architecture, SDK and deployment target with the PreferenceBundle.
include LocalNativeVoiceBuild.mk
include $(THEOS)/makefiles/common.mk

# Rust transport archive: arm64e iOS 15.5, built by the dedicated CI job.
# Override with NV_TRANSPORT_LIB=... to point at another verified archive.
NV_TRANSPORT_LIB ?= $(CURDIR)/Transport/prebuilt/arm64e/libnv_transport.a

TWEAK_NAME = LocalNativeVoice
LocalNativeVoice_FILES = Hooks/LocalNativeVoiceMain.xm Sources/NVCapture.m Sources/NVInputScope.m Sources/NVController.m
LocalNativeVoice_CFLAGS = -fobjc-arc -I./Headers -I./Sources -I./Shared -fvisibility=hidden -DLocalNativeVoice_STRIP_LOGS=1 -include Headers/NVRelease.h
# Export only the four C entry points; the Rust archive contributes ~4.3k
# global symbols that would otherwise bloat the dylib and leak internals.
NV_EXPORTED_SYMBOLS = -Wl,-exported_symbol,_nv_transport_start \
                      -Wl,-exported_symbol,_nv_transport_push \
                      -Wl,-exported_symbol,_nv_transport_finish \
                      -Wl,-exported_symbol,_nv_transport_cancel
LocalNativeVoice_LDFLAGS = -Wl,-x -Wl,-dead_strip $(NV_EXPORTED_SYMBOLS) $(NV_TRANSPORT_LIB)
LocalNativeVoice_FRAMEWORKS = UIKit Foundation CoreFoundation AVFoundation AudioToolbox Security SystemConfiguration
LocalNativeVoice_LIBRARIES = substrate c++ iconv

include $(THEOS_MAKE_PATH)/tweak.mk


