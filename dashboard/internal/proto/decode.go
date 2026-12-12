package proto

import (
	"bytes"
	"encoding/json"
)

// Decode is a line from the capture tool (or, under --agent, the Mac agent): its type, and the message it is (a pointer to one
// of this package's structs), or nil for a type that has no more to it ("bye", "render") or
// that this version does not know. With strict, a field this version does not know is an error.
func Decode(line []byte, strict bool) (string, any, error) {
	var head struct {
		Type string `json:"type"`
	}
	if err := json.Unmarshal(line, &head); err != nil {
		return "", nil, err
	}
	var into any
	switch head.Type {
	case "hello":
		into = &Hello{}
	case "status":
		into = &Status{}
	case "panels":
		into = &Panels{}
	case "view":
		into = &ViewFrame{}
	case "detail":
		into = &Detail{}
	case "log":
		into = &Log{}
	case "agentLog":
		into = &AgentLog{}
	case "agentState":
		into = &AgentState{}
	default:
		return head.Type, nil, nil
	}
	decoder := json.NewDecoder(bytes.NewReader(line))
	if strict {
		decoder.DisallowUnknownFields()
	}
	if err := decoder.Decode(into); err != nil {
		return head.Type, nil, err
	}
	return head.Type, into, nil
}
