# KeyboardPrewarm 2.0.0 · RootHide / arm64e

Independent implementation for iOS 15.5, compatible with [KeyboardPrewarm 1.0.15](https://github.com/stobhk/KeyBoardPrewarm/tree/dddf05b01daecca90e9501060f15abe8df817c39). Not an upstream release. Uses the same package identifier and replaces 1.x.

Only the initial, guarded SpringBoard launch path attempts to show a keyboard. Daily preparation is advisory file-cache prefetch only, not a background extension launch. Diagnostics: Settings or `kpw-diagnose` (`-q` for summary). Device behavior and speed benefit remain unverified; this is a build candidate.
