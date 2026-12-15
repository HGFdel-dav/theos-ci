package catalog

import (
	"bytes"
	"compress/gzip"
	"encoding/json"
	"errors"
	"io"
	"math/rand"
	"os"
	"path/filepath"
	"reflect"
	"strings"
	"testing"
	"time"
)

func TestCatalog45ReadCompatible(t *testing.T) {
	cases := []string{``, `null`, `{}`, `[]`, `1`, `true`, `"str"`, `{"p":null}`, `{"p":{},"p":null}`, `{"p":{"models":{}},"p":{"name":"last"}}`, `{"p":{"NAME":"unicode\uD834\uDD1e","models":{"M":{"cost":{"input":1.234,"output":3},"limit":{"input":4}}}}}`, `{"p":{"id":1}}`, `{"p":{"models":[]}}`, `{"p":{"models":{"m":{"temperature":null,"cost":null}}}}`, `{"p":{"models":{"m":{"cost":{"input":"free"}}}}}`, "{\"p\":{\"name\":\"\xff\"}}", `{"p":{"extra":{"x":[1,{},null]}}}`, `{"p":{"name":"first","name":null}}`, `{} {}`, `{} false`, `{} x`, `{} ]`, `{"p":{}`, `{"p":{},}`, `{"p":{} "z":{}}`, `{"p":{},"q":[]}`}
	for _, s := range cases {
		t.Run(s, func(t *testing.T) {
			var want map[string]mdProvider
			a := json.Unmarshal([]byte(s), &want)
			got, b := readProviders(strings.NewReader(s))
			if (a == nil) != (b == nil) {
				t.Fatalf("old %v new %v", a, b)
			}
			if a == nil && !reflect.DeepEqual(want, got) {
				t.Fatalf("old %#v new %#v", want, got)
			}
		})
	}
}

type catalog45BadReader struct {
	data []byte
	err  error
}

func (r *catalog45BadReader) Read(p []byte) (int, error) {
	if len(r.data) == 0 {
		return 0, r.err
	}
	n := copy(p, r.data)
	r.data = r.data[n:]
	return n, nil
}

// An io.Reader may report its last bytes and a read failure together.
type catalog45LastRead struct{ err error }

func (r *catalog45LastRead) Read(p []byte) (int, error) {
	if r.err == nil {
		return 0, io.EOF
	}
	err := r.err
	r.err = nil
	return copy(p, `{"p":{}}`), err
}

func TestCatalog45FinalReadError(t *testing.T) {
	bad := errors.New("failed with last bytes")
	if m, err := readProviders(&catalog45LastRead{bad}); !errors.Is(err, bad) || m != nil {
		t.Fatalf("failed read accepted: providers=%d, err=%v", len(m), err)
	}
	if m, err := readProviders(&catalog45LastRead{io.EOF}); err != nil || len(m) != 1 {
		t.Fatalf("ordinary EOF rejected: providers=%d, err=%v", len(m), err)
	}
}

func TestCatalog45ReadsEndAndChecksGzip(t *testing.T) {
	sentinel := errors.New("reader failed at footer")
	if _, e := readProviders(&catalog45BadReader{[]byte(`{"p":{}}`), sentinel}); !errors.Is(e, sentinel) {
		t.Fatal(e)
	}
	var b bytes.Buffer
	z := gzip.NewWriter(&b)
	io.WriteString(z, `{"p":{"name":"first"}}`)
	z.Close()
	z = gzip.NewWriter(&b)
	io.WriteString(z, "  \n\t")
	z.Close()
	blob := b.Bytes()
	for _, n := range []int{0, 1, 9, len(blob) - 8, len(blob) - 1, len(blob)} {
		r, e := gzip.NewReader(bytes.NewReader(blob[:n]))
		var m map[string]mdProvider
		if e == nil {
			m, e = readProviders(r)
			r.Close()
		}
		if (n == len(blob)) != (e == nil) {
			t.Fatalf("cut %d err %v", n, e)
		}
		if e == nil && m["p"].Name != "first" {
			t.Fatal(m)
		}
	}
	for _, n := range []int{len(blob) - 1, len(blob) - 8} {
		a := bytes.Clone(blob)
		a[n] ^= 0xff
		r, e := gzip.NewReader(bytes.NewReader(a))
		if e == nil {
			_, e = readProviders(r)
			r.Close()
		}
		if e == nil {
			t.Fatal("accepted corrupt footer")
		}
	}
}

func TestCatalog45FallbackOrder(t *testing.T) {
	home := t.TempDir()
	t.Setenv("HOME", home)
	t.Setenv("XDG_CACHE_HOME", filepath.Join(home, "cache"))
	own, other := CachePath(), opencodeCache()
	write := func(p, b string) {
		t.Helper()
		os.MkdirAll(filepath.Dir(p), 0700)
		if e := os.WriteFile(p, []byte(b), 0600); e != nil {
			t.Fatal(e)
		}
	}
	was := bundledOn
	bundledOn = false
	t.Cleanup(func() { bundledOn = was; Reset() })
	write(own, `{"p":{"name":"own"}}`)
	write(other, `{"p":{"name":"backup"}}`)
	if m := readCatalog(); len(m) != 1 || m["p"].Name != "own" {
		t.Fatal("own source lost")
	}
	for _, bad := range []string{`null`, `{}`, `{"p":{}`, `{"p":{"name":1}}`, `{"p":{}} trailing`} {
		write(own, bad)
		m := readCatalog()
		if len(m) != 1 || m["p"].Name != "backup" {
			t.Fatal("no fallback", bad)
		}
	}
	os.Remove(own)
	if m := readCatalog(); m["p"].Name != "backup" {
		t.Fatal("missing file")
	}
	os.Remove(other)
	if m := readCatalog(); m != nil {
		t.Fatal("bundled disabled")
	}
	bundledOn = true
	if m := readCatalog(); len(m) == 0 {
		t.Fatal("no embedded fallback")
	}
}

func TestCatalog45CompactVotesSame(t *testing.T) {
	r := rand.New(rand.NewSource(45))
	words := []string{"", "x", "text,image", "image,text", "a,b,c", "abc", "zz", "2026-01-01", "2026-02-01"}
	for n := 0; n < 800; n++ {
		old := map[string]int{}
		compact := map[string]catalogVotes[string]{}
		ints := map[int]int{}
		ci := map[string]catalogVotes[int]{}
		for j := 0; j < n%47+1; j++ {
			s := words[r.Intn(len(words))]
			old[s]++
			addCatalogVote(compact, "one", s)
			v := r.Intn(9) + 1
			ints[v]++
			addCatalogVote(ci, "one", v)
		}
		v := compact["one"]
		if a, b := mostListed(old), v.best(lessCatalogList); a != b {
			t.Fatal("list tie", old, a, b)
		}
		if a, b := mostNamed(old), v.best(lessCatalogName); a != b {
			t.Fatal("name tie", old, a, b)
		}
		if a, b := mostDated(old), v.best(func(a, b string) bool { return a < b }); a != b {
			t.Fatal("date tie", old, a, b)
		}
		if a, b := mostGiven(ints), ci["one"].best(func(a, b int) bool { return a < b }); a != b {
			t.Fatal("window tie", ints, a, b)
		}
	}
	v := map[string]catalogVotes[int]{}
	for j := 0; j < 9; j++ {
		addCatalogVote(v, "same", 12)
	}
	if v["same"].other != nil {
		t.Fatal("agreed facts allocated conflict map")
	}
}

func TestCatalog45IdleDropsAllFacts(t *testing.T) {
	writeCatalog(t, `{"p":{"models":{"known":{"id":"known","name":"Known","release_date":"2026-01-01","modalities":{"input":["text","image"]},"limit":{"input":20000,"context":30000}}}}}`)
	if !reflect.DeepEqual(InputsOf("known"), []string{"text", "image"}) || ReleasedOf("known") == "" || WholeOf("known", 20000) != 30000 {
		t.Fatal("facts not populated")
	}
	loadKept.last.Store(time.Now().Add(-3 * loadIdle).UnixNano())
	if !dropIdleLoad() {
		t.Fatal("not dropped")
	}
	loadMu.Lock()
	left := inputs != nil || wholes != nil || dates != nil || mdev != nil || built != nil
	loadMu.Unlock()
	if left {
		t.Fatal("facts retained")
	}
	if !reflect.DeepEqual(InputsOf("known"), []string{"text", "image"}) || ReleasedOf("known") != "2026-01-01" || WholeOf("known", 20000) != 30000 {
		t.Fatal("facts not reread")
	}
	Reset()
	loadMu.Lock()
	left = inputs != nil || wholes != nil || dates != nil
	loadMu.Unlock()
	if left {
		t.Fatal("reset differs")
	}
}
