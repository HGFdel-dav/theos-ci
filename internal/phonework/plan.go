// Package phonework spaces out optional warm-ups on a repeatedly launched
// iPhone service. The listener, account maintenance, first model listings,
// plugin host, request paths and launchd policy are not gated by it.
package phonework

import (
	"context"
	"encoding/binary"
	"io"
	"os"
	"path/filepath"
	"time"

	"github.com/yetone/magpie/internal/steady"
)

// Plan is local to one start of the web backend. Zero is the original
// schedule. A sustained series of short-lived processes must not keep
// parsing the usage log, syncing desktop files and downloading a stale
// catalog all together. No timer or sleep is added to regular starts.
type Plan struct {
	Usage, Sync, Refresh time.Duration
}

const (
	stampName = "iphone-starts-v1"
	window    = 90 // seconds, two prior starts in this window
)

// Start is called once, from the background, after binding the web port.
// Only two timestamps are kept in the app cache. This is a hint, not a
// crash counter: a manual restart also counts. Loss or corruption of the
// hint, failed writes and time moving backwards never block serving.
func Start(dir string, now time.Time) Plan {
	if !Enabled || !filepath.IsAbs(dir) {
		return Plan{}
	}
	return record(dir, now.Unix())
}

func record(dir string, now int64) Plan {
	if now <= window || os.MkdirAll(dir, 0o700) != nil {
		return Plan{}
	}
	path := filepath.Join(dir, stampName)
	var first, last int64
	if fi, err := os.Lstat(path); err == nil {
		if !fi.Mode().IsRegular() {
			return Plan{}
		}
		if fi.Size() == 16 {
			f, err := os.Open(path)
			if err != nil {
				return Plan{}
			}
			var data [16]byte
			_, err = io.ReadFull(f, data[:])
			f.Close()
			if err != nil {
				return Plan{}
			}
			first = int64(binary.LittleEndian.Uint64(data[:8]))
			last = int64(binary.LittleEndian.Uint64(data[8:]))
			if first < 0 || first > last || last > now || last < now-window {
				first, last = 0, 0
			}
		}
	} else if !os.IsNotExist(err) {
		return Plan{}
	}
	data := binary.LittleEndian.AppendUint64(nil, uint64(last))
	data = binary.LittleEndian.AppendUint64(data, uint64(now))
	if steady.WriteFile(path, data, 0o600) != nil || first < now-window {
		return Plan{}
	}
	return Plan{Usage: 30 * time.Second, Sync: 40 * time.Second, Refresh: 55 * time.Second}
}

// Ready holds only the optional operation, never the caller serving it.
func Ready(ctx context.Context, delay time.Duration) bool {
	if delay > 0 && ctx.Err() == nil {
		t := time.NewTimer(delay)
		defer t.Stop()
		select {
		case <-ctx.Done():
		case <-t.C:
		}
	}
	return ctx.Err() == nil
}
