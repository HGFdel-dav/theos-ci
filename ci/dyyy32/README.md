# Playback-layout diagnostic lifecycle checks

`run_lifecycle.py` is a local, source-bound checker for the final
`DYYYPlaybackLayoutDiagnostic.{h,m}` candidate. It scans only the nearby DYYY
translation units and the paired `DYYYPlaybackLayoutDiagnosticCore.h`.

## Final run (wait for the parent-provided final SHA)

The SHA is deliberately mandatory; a mismatch records `NOT_RUN` and does not
invoke clang. To inspect current candidate identities without testing:

```sh
python3 tests/lifecycle/run_lifecycle.py --print-input-shas
```

Then pass the final composite SHA supplied by the parent:

```sh
python3 tests/lifecycle/run_lifecycle.py --expected-bundle-sha256 <FINAL_SHA256>
```

Composite identity is SHA-256 of compact, key-sorted JSON mapping the three
exact filenames (`DYYYPlaybackLayoutDiagnostic.h`, `.m`, and
`DYYYPlaybackLayoutDiagnosticCore.h`) to their individual SHA-256 digests.
Alternatively pass both `--expected-h-sha256` and
`--expected-m-sha256`; the Core header is still recorded in the result but is
not an external gate unless `--expected-core-sha256` is also supplied.

The checker:

* verifies public diagnostic declarations, implementation definitions, and
  diagnostic call names found in DYYY source files;
* checks lifecycle source contracts for nested/inactive scope restoration,
  disabled and exception cleanup, pending release, window-change return, and
  absence of fingerprint-cache gating;
* runs Linux clang Objective-C ARC `-fsyntax-only` on the actual `.m` and a
  public-API Objective-C smoke consumer, plus clang Objective-C++ `-fsyntax-only`
  on a `.mm` consumer, using declarations in `fake/`.

This environment has a GNU Objective-C runtime but no GNU Foundation. Therefore
this test set intentionally does **not** execute the implementation or claim
runtime lifecycle behavior. Fake UIKit/Foundation declarations only make
syntax/type checking possible; they do not emulate Apple ARC ownership,
UIKit, dispatch scheduling, real window transitions, or exception behavior.
No object file, binary, iOS machine code, package, or device action is produced.
Static source-contract passes are not dynamic proof. Read `RESULT.json` and the
compiler logs under `checks/lifecycle/run-*` for the exact bound source identity
and outcome.
