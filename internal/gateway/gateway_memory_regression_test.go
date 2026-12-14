package gateway

import (
	"bytes"
	"context"
	"strconv"
	"sync"
	"testing"

	"github.com/yetone/magpie/internal/provider"
)

// A sequence of small cuts must not hide the size of the original segment.
func TestGatewayMemoryRepeatedCuts(t *testing.T) {
	base := bytes.Repeat([]byte("a"), 1<<20)
	pieces := sharedSegs(base, nil)
	for _, n := range []int{960, 880, 800} {
		body := bytes.Clone(base[:n<<10])
		pieces = sharedSegs(body, [][][]byte{pieces})
		if len(pieces) != 1 || !bytes.Equal(pieces[0], body) {
			t.Fatalf("shortened to %d KiB: contents changed", n)
		}
		if shared := &pieces[0][0] == &base[0]; shared != (n > 800) {
			t.Fatalf("shortened to %d KiB: still shares = %v", n, shared)
		}
	}
}

func TestGatewayMemoryPlainReadAndMaskedNeighbor(t *testing.T) {
	fresh(t)
	var tr trace
	defer tr.dropBodies()
	body := grownConversation(5, 16<<10)
	tr.keepBody(1, provider.Anthropic, body, true)
	tr.keepBody(2, provider.Anthropic, bytes.Clone(body), false)
	if len(tr.bodies) != 2 || &tr.bodies[0].segs[0][0] == &tr.bodies[1].segs[0][0] {
		t.Fatal("plain and already masked entries were not kept apart")
	}
	k, done, ok := tr.keptBodyOf(1)
	defer done()
	if !ok || !k.plain || !bytes.Equal(k.body, body) || &k.body[0] == &body[0] {
		t.Fatal("plain read did not get an independent input for masking")
	}
	k.body[0] = '!'
	tr.maskedBody(1, k.body)
	if body[0] != '{' || tr.bodies[0].plain || !bytes.Equal(tr.bodies[1].whole(), body) {
		t.Fatal("masking changed another entry or the original")
	}
}

func TestGatewayMemoryDropDuringComparison(t *testing.T) {
	var tr trace
	defer tr.dropBodies()
	epoch := tr.bodyEpoch
	id := keepImage([]byte(dsBigPNG(1<<12, "old-snapshot")))
	tr.dropBodies()
	tr.storePromptBody(epoch, keptBody{id: 7, n: 1, segs: [][]byte{{'a'}}, images: []int64{id}})
	if len(tr.bodies) != 0 {
		t.Fatal("old entry came back after clear")
	}
	if _, ok := keptImageOf(strconv.FormatInt(id, 10)); ok {
		t.Fatal("stale entry still holds its picture")
	}
	tr.storePromptBody(tr.bodyEpoch, keptBody{id: 8, n: 1, segs: [][]byte{{'b'}}})
	if len(tr.bodies) != 1 || tr.bodies[0].id != 8 {
		t.Fatal("new generation rejected")
	}
}

func TestGatewayMemoryExportCopy(t *testing.T) {
	fresh(t)
	s := &Server{}
	m := &laterMasked{ctx: context.Background(), plain: []byte("full")}
	c := Call{Status: 200, RequestBody: "view", maskIn: m, wholeIn: []byte("full"), wholeOut: []byte("reply")}
	s.record(c)
	rows := s.Recent()
	if len(rows) != 1 || rows[0].RequestBody != "view" || rows[0].maskIn != nil || rows[0].wholeIn != nil || rows[0].wholeOut != nil {
		t.Fatal("ring lost its view or retained an export body")
	}
	if c.maskIn != m || string(m.plain) != "full" || string(c.wholeIn) != "full" || string(c.wholeOut) != "reply" {
		t.Fatal("export owner changed")
	}
}

func TestGatewayMemoryDequeuedReference(t *testing.T) {
	b := roomOf(1 << 20)
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	w := &bodyWaiter{ctx: ctx, n: 1 << 20, in: make(chan struct{})}
	backing := []*bodyWaiter{w}
	b.mu.Lock()
	b.queue = backing
	b.letIn()
	b.mu.Unlock()
	select {
	case <-w.in:
	default:
		t.Fatal("not admitted")
	}
	if backing[0] != nil || roomHeld(b) != w.n {
		t.Fatal("stale waiter reference or lost reservation")
	}
}

func TestGatewayMemoryConcurrentViews(t *testing.T) {
	fresh(t)
	var tr trace
	defer tr.dropBodies()
	var wg sync.WaitGroup
	for worker := range 3 {
		wg.Add(1)
		go func() {
			defer wg.Done()
			for j := range 24 {
				id := int64(worker*100 + j + 1)
				body := grownConversation(5+j%3, 8<<10)
				// Distinguish writers in the final string, not in the JSON syntax.
				body[len(body)-5] = byte('0' + worker)
				tr.keepBody(id, provider.Anthropic, body, false)
				k, done, ok := tr.keptBodyOf(id)
				if j%7 == 0 {
					tr.dropBodies()
				}
				if ok && !bytes.Equal(k.body, body) {
					t.Errorf("wrong snapshot for %d", id)
				}
				done()
			}
		}()
	}
	wg.Wait()
	if len(tr.bodies) > promptBodies {
		t.Fatal("too many views")
	}
}
