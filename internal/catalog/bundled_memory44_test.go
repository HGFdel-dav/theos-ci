package catalog

import (
	"bytes"
	"compress/gzip"
	"io"
	"testing"
)

func TestCatalog44Embedded(t *testing.T) {
	r, err := gzip.NewReader(bytes.NewReader(bundledGz))
	if err != nil {
		t.Fatal(err)
	}
	defer r.Close()
	want, err := io.ReadAll(r)
	if err != nil || len(want) == 0 {
		t.Fatal("bad baseline")
	}
	if got := unpackBundledCatalog(bundledGz); !bytes.Equal(got, want) {
		t.Fatal("shipped catalog changed")
	}
}
func TestCatalog44CheckEnd(t *testing.T) {
	var buf bytes.Buffer
	add := func(text string) {
		z := gzip.NewWriter(&buf)
		if _, err := io.WriteString(z, text); err != nil {
			t.Fatal(err)
		}
		if err := z.Close(); err != nil {
			t.Fatal(err)
		}
	}
	add("first")
	add("second")
	src := buf.Bytes()
	if string(unpackBundledCatalog(src)) != "firstsecond" {
		t.Fatal("lost gzip member")
	}
	for _, i := range []int{0, 1, 4, 10, len(src) - 8, len(src) - 1} {
		if unpackBundledCatalog(src[:i]) != nil {
			t.Fatal("accepted truncated catalog", i)
		}
	}
	for _, i := range []int{len(src) - 8, len(src) - 1} {
		b := bytes.Clone(src)
		b[i] ^= 0xff
		if unpackBundledCatalog(b) != nil {
			t.Fatal("accepted corrupt gzip", i)
		}
	}
}
