package gui

import (
	"context"
	"log"
	"sync"
	"sync/atomic"
	"time"

	"github.com/yetone/magpie/internal/agent"
	"github.com/yetone/magpie/internal/appdir"
	"github.com/yetone/magpie/internal/catalog"
	"github.com/yetone/magpie/internal/codexrelay"
	"github.com/yetone/magpie/internal/egress"
	"github.com/yetone/magpie/internal/filememo"
	"github.com/yetone/magpie/internal/gateway"
	"github.com/yetone/magpie/internal/phonework"
	"github.com/yetone/magpie/internal/provider"
	"github.com/yetone/magpie/internal/usage"
)

// served is the gateway this process serves, nil while another magpie
// has it.
var served atomic.Pointer[gateway.Server]

// backendCtx ends the gateway this process serves (stopServing).
var backendCtx, endBackend = context.WithCancel(context.Background())

// serving is the gateway this process serves, until it has finished.
var serving sync.WaitGroup

// stopServing stops this process's gateway taking requests and returns
// once those in flight have finished.
func stopServing() {
	gatewayMu.Lock()
	endBackend()
	gatewayMu.Unlock()
	serving.Wait()
}

// StopServing is stopServing, for a signal Wails doesn't handle (SIGHUP:
// the terminal the app was started from closing), so the gateway drains and
// saves its idle Claude sessions before magpie dies of it.
func StopServing() { stopServing() }

// startBackend starts what serves the page and the agents: the gateway,
// unless another magpie has it (then that one serves and this one only
// shows its status, and gw is nil — until that one is gone: a magpie left
// running from before an update, a magpie serve in a terminal), and the
// model lists kept warm.
func startBackend() (gw *gateway.Server) {
	gateway.Window = true // the routing this process serves is shown on its page
	gw = serveGateway()
	go watchGateway(backendCtx, gatewayWatch)
	// Claude's way out looked up in this process, for its editor, the
	// line over Providers and the tray, when another magpie serves the
	// gateway too (egress.Keep: one at a time with the gateway's)
	go egress.Keep(backendCtx, provider.ClaudeProxies)
	// Record launch hints off the listener's path. A page can always read
	// its usage on demand; only the speculative read waits.
	go warmBackend(backendCtx, gw != nil)
	// Codex's background app-server, restarted when it has the list from
	// before a change and no codex session is on it (luci)
	go agent.KeepCodexDaemonCurrent(backendCtx)
	// the compactions magpie made in Codex's threads written as Codex's
	// own, so a thread goes on when Codex talks to OpenAI itself
	go agent.KeepCodexRolloutsPortable(backendCtx)
	// memory kept here as the app keeps it, magpie web's and magpie serve
	// --web's backend too (#7399): read from conversations by the one
	// serving the gateway
	memoryKept = keepMemory(backendCtx, served.Load)
	return gw
}

// warmBackend never waits in the request path. Keep the vendor listing,
// shipped fallback and updates requested by users available immediately.
func warmBackend(ctx context.Context, ownsGateway bool) {
	if ctx.Err() != nil {
		return
	}
	var plan phonework.Plan
	if phonework.Enabled && ownsGateway {
		plan = phonework.Start(appdir.Cache(), time.Now())
	}
	go func() {
		if phonework.Ready(ctx, plan.Usage) {
			defer filememo.Hold()()
			usage.ReadAhead()
		}
	}()
	catalog.Seed()
	if catalog.Source() == "" {
		// No usable cached file: retain the original immediate fallback.
		syncCtx, cancel := context.WithTimeout(ctx, 30*time.Second)
		if err := catalog.Sync(syncCtx); err != nil {
			log.Println("catalog:", err)
		}
		cancel()
	}
	if ctx.Err() != nil {
		return
	}
	go catalog.KeepFreshWhen(func() bool { return phonework.Ready(ctx, plan.Refresh) })
	provider.FetchNew(20 * time.Second)
	if phonework.Ready(ctx, plan.Sync) {
		agent.SyncCatalog()
	}
}

// gatewayWatch is how often a magpie without the gateway looks for it gone.
const gatewayWatch = 15 * time.Second

// watchGateway takes the gateway up once the magpie that had it is gone,
// looking every so often until ctx ends: a watch that outlived it would
// start a gateway after this one has stopped serving.
func watchGateway(ctx context.Context, every time.Duration) {
	t := time.NewTicker(every)
	defer t.Stop()
	for {
		select {
		case <-ctx.Done():
			return
		case <-t.C:
		}
		gatewayMu.Lock()
		if ctx.Err() == nil && served.Load() == nil {
			// gone, or an older copy of the app done with its requests
			// (otherServes): served here; else looked at again next time
			serveGatewayLocked()
		}
		gatewayMu.Unlock()
	}
}

// takenSaid: the log has said the gateway's port is taken by one that
// doesn't answer, said once until it is free again.
var takenSaid atomic.Bool

// gatewayMu keeps one start of the gateway here at a time: the watch's,
// a restart's, a take-over's (takeover.go).
var gatewayMu sync.Mutex

// servedRun ends the gateway this process serves, and is closed once it
// has, for a restart; under gatewayMu.
var servedRun struct {
	stop context.CancelFunc
	done chan struct{}
}

// serveGateway starts the gateway here when no magpie has it: the one
// started, or nil.
func serveGateway() *gateway.Server {
	gatewayMu.Lock()
	defer gatewayMu.Unlock()
	return serveGatewayLocked()
}

func serveGatewayLocked() *gateway.Server {
	if backendCtx.Err() != nil {
		return nil
	}
	// paused by the user (gatewaypause.go): nothing serves it until resumed
	if pausedNow() {
		return nil
	}
	// handing over, the one there is this one's predecessor, which lets go
	// once this one listens beside it
	// so is the one that handed this one its socket, still finishing its
	// requests on it (gui/handover.go)
	if !gateway.Handover && !gateway.Inherited() {
		// the Codex relay a magpie quitting left at the port (codexrelay)
		// lets go of it, finishing the turns it streams
		codexrelay.Leave()
		// another magpie serving it: said on the page when its version
		// isn't this one's, and quit when it is an older copy of the app
		// with nothing in flight (gateway_older.go)
		if o := gateway.ServedBy(); o.Running {
			if !otherServes(o) {
				return nil
			}
			// the relay the one quit may have left at the port
			codexrelay.Leave()
		}
		// a magpie too busy to answer the question in time (a small
		// server, one starting), or another program, has the port: a
		// second listen only fails (K.Liu on Discord: magpie web beside
		// the service logged "bind: address already in use")
		if gateway.Taken() {
			if !takenSaid.Swap(true) {
				log.Printf("gateway: %s is taken but doesn't answer as magpie yet; this magpie serves the gateway once it is free", gateway.URL())
				// who has it, when that can be read: the page says it too
				if h, ok := gateway.NoteHeld(); ok {
					log.Printf("gateway: %s", h.Sentence())
				}
			}
			return nil
		}
	}
	takenSaid.Store(false)
	gatewayOther.Store(nil)
	gateway.ClearHeld()
	gw := gateway.New()
	served.Store(gw)
	serving.Add(1)
	ctx, stop := context.WithCancel(backendCtx)
	done := make(chan struct{})
	servedRun.stop, servedRun.done = stop, done
	go func() {
		defer serving.Done()
		defer close(done)
		defer stop()
		if err := gw.ListenAndServe(ctx); err != nil {
			log.Println("gateway:", err)
			served.CompareAndSwap(gw, nil) // another took the port first
		}
	}()
	return gw
}
