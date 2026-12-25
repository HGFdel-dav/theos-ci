//go:build magpiephone

package phonework

// Enabled is set only by the iOS build. Its Go target is darwin/arm64,
// the same as an Apple Silicon Mac. GOOS alone cannot distinguish them.
const Enabled = true
