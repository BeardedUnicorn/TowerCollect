package ui

import (
	"fmt"
	"strings"
	"testing"

	"github.com/charmbracelet/x/ansi"

	"towercollect/dashboard/internal/proto"
)

// agentLines is the agent's log as it might stand: the newest line last.
func agentLines(count int) []proto.AgentLine {
	var out []proto.AgentLine
	for index := 1; index <= count; index++ {
		out = append(out, proto.AgentLine{At: fmt.Sprintf("22:%02d:09", index%60), Area: "command", Text: fmt.Sprintf("line %d of the agent", index)})
	}
	out[len(out)-1] = proto.AgentLine{At: "22:59:59", Area: "database", Warn: true, Text: "the newest line"}
	return out
}

func drawn(t *testing.T, s *State, u *UI) []string {
	t.Helper()
	lines := strings.Split(ansi.Strip(Render(s, u)), "\n")
	if len(lines) != u.H {
		t.Fatalf("%dx%d: %d rows", u.W, u.H, len(lines))
	}
	for row, line := range lines {
		if cells(line) != u.W {
			t.Fatalf("%dx%d: row %d is %d cells: %q", u.W, u.H, row, cells(line), line)
		}
	}
	return lines
}

func rowOf(lines []string, text string) int {
	for row, line := range lines {
		if strings.Contains(line, text) {
			return row
		}
	}
	return -1
}

func TestTheAgentWithNoCaptureShowsItsHeaderAndItsLog(t *testing.T) {
	for _, size := range [][2]int{{120, 34}, {60, 16}, {200, 60}} {
		s := State{Views: map[int]proto.ViewFrame{}, Agent: true}
		u := NewUI(size[0], size[1])
		s.SetAgentState(&u, proto.AgentState{Word: "no capture running", Mark: "○", Tone: "muted", Facts: []string{"signed in as someone"}, LogFile: "agent.log"})
		s.AddAgentLog(agentLines(80))
		lines := drawn(t, &s, &u)
		if !strings.Contains(lines[0], "TowerCollect agent") || !strings.Contains(lines[0], "no capture running") {
			t.Fatalf("%dx%d: the header is %q", size[0], size[1], lines[0])
		}
		if rowOf(lines, "AGENT LOG") != 1 {
			t.Fatalf("%dx%d: the agent's log is not under the header: %q", size[0], size[1], lines)
		}
		// The log fills the screen, the newest line last, above the footer.
		if !strings.Contains(lines[len(lines)-2], "! database  the newest line") || !strings.Contains(lines[2], "line ") {
			t.Fatalf("%dx%d: %q", size[0], size[1], lines)
		}
		if !strings.Contains(lines[len(lines)-1], "q stop the agent") || strings.Contains(lines[len(lines)-1], "·  ") || strings.HasPrefix(lines[len(lines)-1], " ·") {
			t.Fatalf("%dx%d: the footer is %q", size[0], size[1], lines[len(lines)-1])
		}
	}
}

func TestTheAgentsLogIsTheLastPanelOfACapture(t *testing.T) {
	for _, size := range [][2]int{{120, 34}, {150, 44}, {80, 24}, {240, 70}} {
		width, height := size[0], size[1]
		fixture(t, width, height, func(s *State, u *UI) {
			s.Agent = true
			s.AgentState = proto.AgentState{Tool: true, LogFile: "agent.log"}
			s.AgentLog = nil
			s.AddAgentLog(agentLines(30))
			lines := drawn(t, s, u)
			name := fmt.Sprintf("%dx%d view %d", width, height, u.View(s))
			// Everything the capture's own screen has, and the agent's log under it all.
			for _, wanted := range []string{"THIS WAVE", "TOTAL ENEMIES", "EVENTS", "Tier 1 · Wave 320"} {
				if rowOf(lines, wanted) < 0 {
					t.Fatalf("%s: no %q", name, wanted)
				}
			}
			agent := rowOf(lines, "AGENT LOG")
			if agent <= rowOf(lines, "EVENTS") || (rowOf(lines, "LOG · ") >= 0 && agent <= rowOf(lines, "LOG · ")) {
				t.Fatalf("%s: the agent's log is not the last panel: %q", name, lines)
			}
			if !strings.Contains(lines[len(lines)-2], "the newest line") || !strings.Contains(lines[len(lines)-1], "q stop") {
				t.Fatalf("%s: %q", name, lines[agent:])
			}
			if len(lines)-2-agent < 3 {
				t.Fatalf("%s: the agent's log has %d lines", name, len(lines)-2-agent)
			}
		})
	}
}

func TestWithoutTheAgentThereIsNoAgentLog(t *testing.T) {
	fixture(t, 120, 34, func(s *State, u *UI) {
		if strings.Contains(Render(s, u), "AGENT LOG") {
			t.Fatal("the capture's own screen has the agent's log")
		}
	})
}

func TestTheAgentLettingGoOfACaptureForgetsItsFrames(t *testing.T) {
	model, said := told(t)
	model.S.Agent = true
	model.Update(&proto.AgentState{Tool: true})
	if model.S.Idle() || len(model.S.Views) == 0 {
		t.Fatal("a capture's frames were let go while it is shown")
	}
	model.Update(&proto.AgentLog{Lines: agentLines(3)})
	model.Update(&proto.AgentState{Tool: false, Word: "no capture running"})
	if !model.S.Idle() || len(model.S.Views) != 0 || len(model.S.Hello.Groups) != 0 || model.S.Status.HasWaves || len(model.S.AgentLog) != 3 {
		t.Fatalf("%+v", model.S)
	}
	// q is the agent's to act on: it is told, as the capture tool would be.
	press(model, "q")
	if last := (*said)[len(*said)-1]; last.Type != "cmd" || last.Name != "stop" {
		t.Fatalf("%+v", last)
	}
	// With no views, ? still shows the keys.
	press(model, "?")
	if !model.U.ShowHelp {
		t.Fatal("? did not show the keys")
	}
}

func TestTheAgentKeepsItsNewestLines(t *testing.T) {
	s := State{Agent: true}
	s.AddAgentLog(agentLines(agentLogLimit + 20))
	if len(s.AgentLog) != agentLogLimit || s.AgentLog[len(s.AgentLog)-1].Text != "the newest line" {
		t.Fatalf("%d lines, the last %+v", len(s.AgentLog), s.AgentLog[len(s.AgentLog)-1])
	}
}

func TestTheKeysAreAllShownUnderTheAgent(t *testing.T) {
	done := false
	fixture(t, 120, 40, func(s *State, u *UI) {
		if done {
			return
		}
		done = true
		s.Agent = true
		s.AgentState = proto.AgentState{Tool: true}
		s.AddAgentLog(agentLines(10))
		u.ShowHelp = true
		lines := drawn(t, s, u)
		if rowOf(lines, "the agent goes on. With none: the agent") < 0 || rowOf(lines, "these keys") < 0 || rowOf(lines, "AGENT LOG") < 0 {
			t.Fatalf("%q", lines)
		}
	})
}
