package catalog

import (
	"bytes"
	"compress/gzip"
	"encoding/json"
	"fmt"
	"io"
	"os"
	"strings"
)

// readCatalog uses the same fallback order as load. A source is kept only
// after its entire JSON value (and a gzip source's checksum) was read.
func readCatalog() map[string]mdProvider {
	for _, path := range []string{CachePath(), opencodeCache()} {
		f, err := os.Open(path)
		if err != nil {
			continue
		}
		m, err := readProviders(f)
		f.Close()
		if err == nil && len(m) > 0 {
			return m
		}
	}
	if !bundledOn {
		return nil
	}
	bundledUnpacks.Add(1)
	r, err := gzip.NewReader(bytes.NewReader(bundledGz))
	if err != nil {
		return nil
	}
	defer r.Close()
	m, err := readProviders(r)
	if err != nil {
		return nil
	}
	return m
}

// A Reader may return n > 0 and an error together. Decoder.Token can use
// those bytes and read again, so keep the first error through the EOF check.
type catalogSource struct {
	r   io.Reader
	err error
}

func (s *catalogSource) Read(p []byte) (int, error) {
	if s.err != nil {
		return 0, s.err
	}
	n, err := s.r.Read(p)
	s.err = err
	return n, err
}

// A Decoder.Decode of the whole map buffers the whole JSON value. Decode
// one provider at a time so the input buffer need hold only the largest
// provider, not a second copy of the entire catalog. mdProvider still
// uses encoding/json, including its custom Price decoder. No fields or
// providers are filtered out. Duplicate provider keys keep the last value.
func readProviders(r io.Reader) (map[string]mdProvider, error) {
	d := json.NewDecoder(&catalogSource{r: r})
	tok, err := d.Token()
	if err != nil {
		return nil, err
	}
	var m map[string]mdProvider
	if tok != nil {
		if tok != json.Delim('{') {
			return nil, fmt.Errorf("catalog must be an object")
		}
		m = map[string]mdProvider{}
		for d.More() {
			key, err := d.Token()
			if err != nil {
				return nil, err
			}
			id, ok := key.(string)
			if !ok {
				return nil, fmt.Errorf("catalog key must be a string")
			}
			var p mdProvider
			if err := d.Decode(&p); err != nil {
				return nil, err
			}
			m[id] = p
		}
		if tok, err = d.Token(); err != nil {
			return nil, err
		}
		if tok != json.Delim('}') {
			return nil, fmt.Errorf("catalog object is not closed")
		}
	}
	// Reject a second value and trailing garbage as json.Unmarshal does.
	// Reading to EOF also checks every gzip member, including the footer.
	if _, err := d.Token(); err != io.EOF {
		if err == nil {
			err = fmt.Errorf("trailing catalog value")
		}
		return nil, err
	}
	return m, nil
}

// Most ids get the same fact from all the providers serving them. Keep
// that first value in the outer map; allocate a second map only for an
// actual disagreement. Counts and tie-breaking are unchanged.
type catalogVotes[T comparable] struct {
	first T
	count int
	other map[T]int
}

func addCatalogVote[T comparable](all map[string]catalogVotes[T], id string, key T) {
	v := all[id]
	if v.count == 0 {
		v.first = key
	}
	if key == v.first {
		v.count++
	} else {
		if v.other == nil {
			v.other = map[T]int{}
		}
		v.other[key]++
	}
	all[id] = v
}

func (v catalogVotes[T]) best(less func(T, T) bool) T {
	key, count := v.first, v.count
	for k, n := range v.other {
		if n > count || n == count && less(k, key) {
			key, count = k, n
		}
	}
	return key
}

func lessCatalogList(a, b string) bool {
	ac, bc := strings.Count(a, ","), strings.Count(b, ",")
	return ac < bc || ac == bc && a < b
}
func lessCatalogName(a, b string) bool {
	return len(a) < len(b) || len(a) == len(b) && a < b
}

// clearLoadedCatalog is called with loadMu held, both when the source
// changed and when the last read has been idle. Neither path may retain
// just some of the facts derived from the catalog being discarded.
func clearLoadedCatalog() {
	loaded = false
	built = nil
	gen++
	mdev, images, inputs, windows, outputs, efforts, thinks, names, listed, canonical, labs, normal = nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil
	wholes, dates = nil, nil
}

// The maps are immutable after loadGenLocked completes. Keep references
// from one load while a reset or idle drop replaces the package variables.
// Capture under loadMu for queries of facts cleared by the idle drop.
type catalogSpelling struct {
	listed, canonical map[string]bool
	normal            map[string]string
}

func loadedSpelling() catalogSpelling {
	return catalogSpelling{listed: listed, canonical: canonical, normal: normal}
}
