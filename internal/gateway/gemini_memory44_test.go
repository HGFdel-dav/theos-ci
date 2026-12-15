package gateway

import (
	"bytes"
	"encoding/json"
	"fmt"
	"strings"
	"testing"
)

// Independent round-trip oracle for the representation used before this change.
func geminiRoundTrip43(r *Request, model string) ([]byte, error) {
	var w struct {
		Request map[string]any `json:"request"`
	}
	if err := json.Unmarshal(buildCodeAssistSent(r, model, "gemini"), &w); err != nil {
		return nil, err
	}
	m := w.Request
	if v, ok := m["systemInstruction"].(map[string]any); ok {
		delete(v, "role")
	}
	delete(m, "stream")
	if len(r.GenConfig) > 0 {
		g, ok := m["generationConfig"].(map[string]any)
		if !ok {
			g = map[string]any{}
			m["generationConfig"] = g
		}
		for k, v := range r.GenConfig {
			if _, ok := g[k]; !ok {
				g[k] = json.RawMessage(v)
			}
		}
	}
	m["model"] = model
	return marshalBody(m, "")
}

func fixtureGemini44(n int) *Request {
	temp := 0.0
	r := &Request{System: strings.Repeat("s", 109480), MaxTokens: 1, Temp: &temp}
	for i := 0; i < 10; i++ {
		r.Tools = append(r.Tools, Tool{Name: fmt.Sprintf("tool_%d", i), Description: fmt.Sprintf("synthetic %d", i), Schema: json.RawMessage(`{"type":"object","properties":{"n":{"type":"integer"}}}`)})
	}
	for i := 0; i < n; i++ {
		r.Messages = append(r.Messages, Message{Role: []string{"user", "assistant"}[i%2], Parts: []Part{{Kind: Text, Text: fmt.Sprintf("case%d:", i) + strings.Repeat("abcd ", 710)}}})
	}
	r.Messages = append(r.Messages, Message{Role: "user", Parts: []Part{{Kind: Text, Text: "ok"}}})
	return r
}

func matchGemini44(t *testing.T, r *Request) {
	t.Helper()
	const model = "gemini-4-neon"
	want, e := geminiRoundTrip43(r, model)
	for i := 0; i < 2; i++ {
		got, err := buildGemini(r, model)
		if fmt.Sprint(err) != fmt.Sprint(e) || !bytes.Equal(got, want) {
			t.Fatalf("attempt %d changed wire: sizes %d vs %d, errors %v vs %v", i, len(got), len(want), err, e)
		}
		if e == nil && !json.Valid(got) {
			t.Fatal("invalid body")
		}
		if len(got) > 0 {
			got[0] = '!'
		} // discarding an attempt cannot affect the next
	}
}

func TestGemini44WarmHistory(t *testing.T) {
	r := fixtureGemini44(413)
	before := buildCodeAssistSent(r, "gemini-4-neon", "gemini")
	matchGemini44(t, r)
	if len(r.Messages) != 414 || !bytes.Equal(before, buildCodeAssistSent(r, "gemini-4-neon", "gemini")) {
		t.Fatal("input was changed")
	}
}
func TestGemini44ToolsAndResult(t *testing.T) {
	r := fixtureGemini44(3)
	r.ToolChoice = "name:tool_1"
	r.GenConfig = map[string]json.RawMessage{"maxOutputTokens": json.RawMessage(`42`), "extra": json.RawMessage(`{"b": 2, "a":3}`)}
	r.Messages = append(r.Messages, Message{Role: "assistant", Parts: []Part{{Kind: ToolCall, ID: "c.1", Signature: "sig", Name: "tool_1", Args: json.RawMessage(`{"z":9007199254740993,"a":1.0,"x":[null,true]}`)}}}, Message{Role: "user", Parts: []Part{{Kind: ToolResult, CallID: "c.1", Text: "result <&>\u2028", Images: []Part{{Kind: Image, MediaType: "image/png", Data: "YWJj"}}}, {Kind: Text, Text: "next"}}})
	matchGemini44(t, r)
	r.Messages = r.Messages[:len(r.Messages)-1]
	matchGemini44(t, r)
}
func TestGemini44TextAndEscapes(t *testing.T) {
	matchGemini44(t, &Request{})
	for _, s := range []string{"", "\x00\r\n\t\"\\<>&\u2028\u2029", "中文🔆", "a\xffb", strings.Repeat("长", 12000)} {
		r := &Request{Messages: []Message{{Role: "user", Parts: []Part{{Kind: Text, Text: s, Signature: "test"}}}}, Stop: []string{"end"}}
		matchGemini44(t, r)
	}
}
func TestGemini44RejectBadInputs(t *testing.T) {
	for _, raw := range []string{`{`, `{"n":1e400}`} {
		r := &Request{Messages: []Message{{Role: "assistant", Parts: []Part{{Kind: ToolCall, Name: "tool", ID: "id", Args: json.RawMessage(raw)}}}}}
		if _, err := buildGemini(r, "gemini-4-neon"); err == nil {
			t.Fatal("bad arguments accepted")
		}
		matchGemini44(t, r)
	}
}
func TestGemini44Isolation(t *testing.T) {
	r := fixtureGemini44(2)
	v, err := buildVertex(r, "gemini-2.5-pro")
	if err != nil {
		t.Fatal(err)
	}
	matchGemini44(t, r)
	r.Messages[1].Parts[0].Text = "replacement"
	matchGemini44(t, r)
	if w, err := buildVertex(fixtureGemini44(2), "gemini-2.5-pro"); err != nil || !bytes.Equal(w, v) {
		t.Fatal("Vertex changed across attempts")
	}
}
