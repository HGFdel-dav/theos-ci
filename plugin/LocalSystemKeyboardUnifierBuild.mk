# Development package gate: build only on the fixed Apple CI branch; never install.
# Device acceptance is deliberately NOT a prerequisite for generating a test DEB.
ifneq ($(LKU_PACKAGE_CANDIDATE),1)
$(error PACKAGE_CANDIDATE_OPT_IN_REQUIRED)
endif
ifneq ($(GITHUB_ACTIONS),true)
$(error CI_ONLY_GITHUB_ACTIONS_REQUIRED)
endif
ifneq ($(GITHUB_REPOSITORY),HGFdel-dav/theos-ci)
$(error CI_ONLY_REPOSITORY_MISMATCH)
endif
ifneq ($(GITHUB_REF),refs/heads/test/keyboard-unifier-package-015-ownerfix-dsym-20261214)
$(error CI_ONLY_BRANCH_MISMATCH)
endif
ifneq ($(GITHUB_EVENT_NAME),push)
$(error CI_ONLY_PUSH_REQUIRED)
endif
ifneq ($(GITHUB_RUN_ATTEMPT),1)
$(error CI_ONLY_FIRST_ATTEMPT_REQUIRED)
endif
ifneq ($(shell uname -s),Darwin)
$(error CI_ONLY_APPLE_RUNNER_REQUIRED)
endif
ifeq ($(strip $(MAKECMDGOALS)),)
$(error PACKAGE_CANDIDATE_EXPLICIT_GOAL_REQUIRED)
endif
# package/stage are allowed here; install, uninstall, do, show and arbitrary goals are not.
override _LKU_PACKAGE_GOALS := clean all package stage internal-all internal-clean internal-stage internal-tweak-all internal-tweak-clean internal-tweak-stage internal-bundle-all internal-bundle-clean internal-bundle-stage internal-library-compile internal-bundle-compile internal-tweak-compile
ifneq ($(strip $(filter-out $(_LKU_PACKAGE_GOALS),$(MAKECMDGOALS))),)
$(error PACKAGE_CANDIDATE_INSTALL_OR_UNKNOWN_GOAL_FORBIDDEN)
endif
ifneq ($(THEOS_PACKAGE_SCHEME),roothide)
$(error CI_ONLY_ROOTHIDE_REQUIRED)
endif
override DEBUG = 0
override FINALPACKAGE = 1
override ARCHS = arm64e
override TARGET = iphone:clang:15.5:15.0
# gzip is supported on the fixed Apple runner and by Debian consumers.
THEOS_PLATFORM_DEB_COMPRESSION_TYPE = gzip
