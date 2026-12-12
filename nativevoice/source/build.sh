#!/bin/sh
set -eu
cd "$(dirname "$0")"

if [ "$#" -eq 0 ]; then
    set -- roothide
elif [ "$#" -eq 1 ] && [ "$1" = all ]; then
    set -- rootful rootless roothide
fi

# Validate every scheme before starting a build.
for scheme in "$@"; do
    case "$scheme" in
        rootful|rootless|roothide) ;;
        *) printf 'Unknown scheme: %s\n' "$scheme" >&2; exit 2 ;;
    esac
done

LIB="${NV_TRANSPORT_LIB:-$PWD/Transport/prebuilt/arm64e/libnv_transport.a}"

# Only the arm64e Rust archive has been ABI-verified (CI run 49036532737:
# 373/373 members arm64e, minos 15.5.0). Anything else must stay unbuilt
# rather than silently mixing a different architecture into the tweak.
if [ ! -f "$LIB" ]; then
    printf 'BLOCKED: verified arm64e transport archive not found: %s\n' "$LIB" >&2
    printf 'Build it first (CI: .github/workflows/nativevoice-transport-arm64e.yml).\n' >&2
    exit 3
fi

ARCHS_OUT="$(lipo -archs "$LIB" 2>/dev/null || true)"
case " $ARCHS_OUT " in
    *" arm64e "*) ;;
    *)
        printf 'BLOCKED: %s has architectures "%s", expected arm64e\n' "$LIB" "$ARCHS_OUT" >&2
        exit 3
        ;;
esac

for scheme in "$@"; do
    case "$scheme" in
        roothide) ;;
        *)
            printf 'BLOCKED: scheme %s needs a verified arm64 transport archive; only roothide/arm64e is verified.\n' "$scheme" >&2
            exit 3
            ;;
    esac
done

for scheme in "$@"; do
    printf '==> building %s with %s\n' "$scheme" "$LIB"
    make clean >/dev/null 2>&1 || true
    make package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME="$scheme" NV_TRANSPORT_LIB="$LIB"
done
