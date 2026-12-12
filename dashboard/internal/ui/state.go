// Package ui is the dashboard: what it has been told, what the keys have chosen, and the
// drawing of both at a terminal's size. Render is a function of those three and nothing else,
// so the live program, --render and the tests draw the same thing.
package ui

import (
	"strings"

	"towercollect/dashboard/internal/proto"
)

// State is what the capture tool has said.
type State struct {
	Hello  proto.Hello
	Status proto.Status
	Panels proto.Panels
	// The newest frame of each view, by the view's number.
	Views  map[int]proto.ViewFrame
	Detail *proto.Detail
	Log    []proto.LogLine

	// Agent is a dashboard the Mac agent started (--agent): the agent's own log is its last
	// panel, and with no capture to show, the agent's header and log are all there is.
	Agent      bool
	AgentState proto.AgentState
	AgentLog   []proto.AgentLine
}

// agentLogLimit is how many of the agent's lines are kept: its file has every one.
const agentLogLimit = 500

// Idle is a dashboard under the agent with no capture to show (yet): the agent's header and log.
func (s *State) Idle() bool {
	return s.Agent && (!s.AgentState.Tool || len(s.Hello.Groups) == 0)
}

// SetAgentState takes how the agent stands. With no tool to show, what the last one sent is let go.
func (s *State) SetAgentState(u *UI, state proto.AgentState) {
	if !state.Tool {
		s.Hello, s.Status, s.Panels = proto.Hello{}, proto.Status{}, proto.Panels{}
		s.Views, s.Detail, s.Log = map[int]proto.ViewFrame{}, nil, nil
		u.LogScroll, u.Detail = 0, -1
	}
	s.AgentState = state
}

// AddAgentLog takes new lines of the agent's log, keeping the newest.
func (s *State) AddAgentLog(lines []proto.AgentLine) {
	s.AgentLog = append(s.AgentLog, lines...)
	if len(s.AgentLog) > agentLogLimit {
		s.AgentLog = append([]proto.AgentLine(nil), s.AgentLog[len(s.AgentLog)-agentLogLimit:]...)
	}
}

// The log panel's filters.
const (
	LogAll = iota
	LogReaders
	LogOff
)

// UI is what the keys have chosen, and the terminal's size.
type UI struct {
	W, H int
	// The view chosen, or nil until one is: then the capture tool's default is shown.
	Chosen       *int
	Capture      int
	InfoType     int
	TrendSection int
	// The row picked in a view with rows to pick from.
	Pick     int
	ShowHelp bool
	// How many waves back the wave table is of, or -1 when it is not shown.
	Detail          int
	SweepPage       int
	LogFilter       int
	LogFilterChosen bool
	LogScroll       int
	// What is lit for a moment because it has just changed ("title", "count", "learned").
	Lit map[string]bool
	// The frame of what turns while the dashboard waits.
	Spin int
}

// NewUI is the dashboard before any key.
func NewUI(w, h int) UI { return UI{W: w, H: h, Detail: -1} }

// View is the number of the view that is showing.
func (u *UI) View(s *State) int {
	if u.Chosen != nil {
		return *u.Chosen
	}
	return s.Status.DefaultView
}

// Show is what the capture tool is to send for the view that is showing.
func (u *UI) Show(s *State) proto.Show {
	return proto.Show{View: u.View(s), Capture: u.Capture, InfoType: u.InfoType, TrendSection: u.TrendSection, Detail: u.Detail, Pick: u.Pick}
}

// views is every view in the order of the tabs.
func (s *State) views() []proto.ViewName {
	var out []proto.ViewName
	for _, group := range s.Hello.Groups {
		out = append(out, group.Views...)
	}
	return out
}

// place is where a view is: its group's index, its index among the group's views.
func (s *State) place(view int) (int, int) {
	for g, group := range s.Hello.Groups {
		for v, each := range group.Views {
			if each.ID == view {
				return g, v
			}
		}
	}
	return 0, 0
}

func (s *State) viewName(view int) proto.ViewName {
	g, v := s.place(view)
	if g < len(s.Hello.Groups) && v < len(s.Hello.Groups[g].Views) {
		return s.Hello.Groups[g].Views[v]
	}
	return proto.ViewName{}
}

// shows is whether the log panel's filter shows a line. A wave's line counts as a reader's
// when a vote read any of it.
func shows(filter int, line proto.LogLine) bool {
	if filter != LogReaders {
		return true
	}
	return line.Kind == "vote" || line.Kind == "learned" || (line.Kind == "wave" && strings.Contains(line.Text, "vote"))
}

// ShownLog is the log's lines as the filter leaves them.
func (s *State) ShownLog(filter int) []proto.LogLine {
	if filter != LogReaders {
		return s.Log
	}
	var out []proto.LogLine
	for _, line := range s.Log {
		if shows(filter, line) {
			out = append(out, line)
		}
	}
	return out
}

// AddLog takes new lines of the log. A panel that is scrolled back stays on the lines it was
// showing.
func (s *State) AddLog(u *UI, lines []proto.LogLine) {
	for _, line := range lines {
		s.Log = append(s.Log, line)
		if u.LogScroll > 0 && shows(u.LogFilter, line) {
			u.LogScroll++
		}
	}
	limit := s.Hello.LogLimit
	if limit <= 0 {
		limit = 1000
	}
	if len(s.Log) > limit {
		s.Log = append([]proto.LogLine(nil), s.Log[len(s.Log)-limit:]...)
	}
}
