package phonework

import (
	"context"
	"os"
	"path/filepath"
	"testing"
	"time"
)

func TestLaunch(t *testing.T) {
	dir := t.TempDir()
	for i, x := range []int64{1000, 1015, 1031, 1060, 1160, 1175, 1190, 1050, 1065, 1080} {
		plan := Start(dir, time.Unix(x, 0))
		want := Enabled && (i == 2 || i == 3 || i == 6 || i == 9)
		if (plan != (Plan{})) != want || want && !(plan.Usage == 30*time.Second && plan.Sync == 40*time.Second && plan.Refresh == 55*time.Second) {
			t.Fatalf("%d: %v", i, plan)
		}
	}
	st, err := os.Stat(filepath.Join(dir, stampName))
	if Enabled && (err != nil || st.Size() != 16 || st.Mode().Perm() != 0600) || !Enabled && !os.IsNotExist(err) {
		t.Fatal(st, err)
	}
}
func TestBadRecord(t *testing.T) {
	dir := t.TempDir()
	p := filepath.Join(dir, stampName)
	if err := os.WriteFile(p, []byte("oops"), 0600); err != nil {
		t.Fatal(err)
	}
	if record(dir, 400) != (Plan{}) || record(p, 400) != (Plan{}) || record(dir, 445) != (Plan{}) || record(dir, 490) == (Plan{}) || record(dir, 536) != (Plan{}) {
		t.Fatal("bad record, path, or 90s boundary")
	}
}
func TestWait(t *testing.T) {
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	if !Ready(ctx, 0) || !Ready(ctx, time.Millisecond) {
		t.Fatal("not ready")
	}
	go func() { time.Sleep(time.Millisecond); cancel() }()
	if Ready(ctx, time.Second) || Ready(ctx, 0) {
		t.Fatal("late work")
	}
}
