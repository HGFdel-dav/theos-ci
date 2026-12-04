# SwapTune manual budget core — real iOS15.5 and native validation only

This existing isolated diagnostic branch is not a production build or install
channel. Parent e5b53e3b6f6b89a2b8b440b69e1144ca0db690b3 passed the previous
whole-source iOS15.5 syntax and host maintenance tests. This revision adds the
sealed explicit manual budget action and its tests, not a new installation.
It includes the current storage-preflight dependency and its required tests;
there is no separate cache-only push/run.

The 47 files in `diagnostic/INPUTS.sha256` are exact sealed local inputs: every
real CLI/Prefs source and its headers/license, native fixtures, target syntax
script, source guards, existing environment verifier, budget tests and the
CLI entitlement description needed by those tests. They are not rewritten to
make validation pass. `PUBLIC-FILES.txt` lists the complete 52-file public tree,
including itself and the unchanged ephemeral-runner setup script. This is the
approved dependency set, not the whole plugin archive. No package control,
Theos project Makefile, DEB/IPA, device evidence, private preference values or
credentials are included. The entitlement is inspected as text, never used to
sign or run a privileged budget reset on the runner.

One macOS 15 Intel / Xcode16.4 job runs two independent required checks:

1. Prepare RootHide Theos at 958fea4f779943505b15b93c88bb4db8d97b346d,
   headers at e1132e2bbc3ca15c50e2311bcd349cb7353409e1 and lib stubs at
   85e9b5b8aff11bbefc59525c64c8f55149926e56. Fetch the verbatim iPhoneOS15.5
   SDK tree at xybp888/iOS-SDKs 31ba85f41ab7d8107c0ebeb31960b63914ade6e4.
   The SDK is a pinned public mirror, not an Apple-distributed download; real
   sysroot/header/version guards must pass. No SDK stubs are invented.
2. Run the sealed target script once: arm64e-apple-ios15.5 with real sysroot,
   every Sources/*.m and Sources/Prefs/*.m, syntax-only. No object generation,
   iOS linking, signing, package build or iOS executable launch.
3. Run the sealed host-native script once even if target setup/syntax failed,
   so native progress is not silently lost. It retains the existing 11 path
   fixtures, actual EXCL capture gate, 11 batch migration scenarios, host source
   syntax and ABI/self-query checks. New controlled-child maintenance queries
   and optional/mandatory pointer contract positive/negative checks must run.
   Nullability/nonnull diagnostics are errors, not hidden warnings.
   Required new budget coverage: 32 cases compile actual Probe, exact policy
   claim and budget CLI function with test syscalls/target/root/cancel sources;
   2 compiled false-success report variants must abort at specific assertions.
   The previously local late-input guard adds 16 temporary-root cases, 3 old
   policy rejections, and an ordinary-save control. These are current input
   dependencies; old successful tests do not prove the new cases passed.
   The real budget syscall is never used by the host fixtures.

The final job requires the RAW outcomes of input verification, pinned setup,
real target syntax and host-native validation all to succeed. A failure is not
made green by continue-on-error. Internal scripts are fail-fast; unvisited
sources/scenarios must be reported as not reached. One run only, no matrix,
retry, automatic repair/re-push, workflow_dispatch, artifact upload or release.

Target syntax success is not a linked or installable iOS product. Host-native
success is not iPhoneOS15.5 runtime/arm64e validation, proof that real writers
are quiescent, target RootHide path/permission/notification behavior or power-loss
safety. The maintenance scan does not freeze writers. Old CFPreferences cache
coordination is unresolved; no Synchronize/purge/kill workaround is attempted.
Product migration, ordinary sysctl/kernel/priority/cleanup/capacity gates remain
closed. The source has a separate explicit manual budget-write exception. Its
100-to-100 write resets a window/statistics, may enable extra NAND I/O, is not
reversible, may yield zero budget, and has no automatic retry/kwrite fallback.
The process-local one-shot claim is not cross-process or kernel exclusion.
Nothing here proves the private entitlement, phone kernel acceptance, actual
budget renewal, freezing or Jetsam improvement. Installation and actual budget
execution require separate user approval.

Native fixtures only use fresh temporary roots and controlled host children.
Fixture arrangements or compiler-negative inputs are not runtime fallbacks.
No phone installation, process termination, jailbreak access, logout or reboot
is performed or authorized by this branch.
