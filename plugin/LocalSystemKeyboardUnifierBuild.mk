# Unfinished local candidate: no package may be generated before all release gates pass.
ifneq ($(CI_SYNTAX_ONLY),1)
$(error LOCAL_CANDIDATE_NOT_RELEASE_READY: native ABI, dictionary merge and device acceptance remain unverified)
endif
ifneq ($(GITHUB_ACTIONS),true)
$(error CI_ONLY_GITHUB_ACTIONS_REQUIRED)
endif
ifneq ($(GITHUB_REPOSITORY),HGFdel-dav/theos-ci)
$(error CI_ONLY_REPOSITORY_MISMATCH)
endif
ifneq ($(GITHUB_REF),refs/heads/test/keyboard-unifier-compile-20261213)
$(error CI_ONLY_BRANCH_MISMATCH)
endif
ifneq ($(shell uname -s),Darwin)
$(error CI_ONLY_APPLE_RUNNER_REQUIRED)
endif
ifeq ($(strip $(MAKECMDGOALS)),)
$(error CI_ONLY_EXPLICIT_ALL_REQUIRED)
endif
ifneq ($(strip $(filter-out all internal-tweak-all internal-bundle-all internal-library-compile internal-bundle-compile internal-tweak-compile,$(MAKECMDGOALS))),)
$(error CI_ONLY_PACKAGING_STAGING_INSTALL_FORBIDDEN)
endif
ifneq ($(THEOS_PACKAGE_SCHEME),roothide)
$(error CI_ONLY_ROOTHIDE_REQUIRED)
endif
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
TARGET = iphone:clang:15.5:15.0
else
TARGET = iphone:clang:15.5:15.0
endif
