package ui

import (
	"time"

	tea "charm.land/bubbletea/v2"

	"towercollect/dashboard/internal/proto"
)

// LinkClosed is the capture tool having gone; Bye is its saying the run has ended. (Under
// --agent they are the agent's: a capture that ends there leaves the agent's screen up.)
type (
	LinkClosed struct{}
	Bye        struct{}
	tick       time.Time
)

// Model is the live dashboard: the state, the keys, and the line back to the capture tool.
type Model struct {
	S State
	U UI
	// Send says something to the capture tool.
	Send func(proto.Request)

	ready   bool
	asked   proto.Show
	seq     int
	lit     map[string]time.Time
	ticking bool
}

// NewModel is the dashboard before it has been told anything.
func NewModel(send func(proto.Request)) *Model {
	return &Model{S: State{Views: map[int]proto.ViewFrame{}}, U: NewUI(0, 0), Send: send, lit: map[string]time.Time{}}
}

func (m *Model) Init() tea.Cmd { return nil }

func (m *Model) View() tea.View {
	if m.U.W <= 0 || m.U.H <= 0 {
		return tea.NewView("")
	}
	view := tea.NewView(Render(&m.S, &m.U))
	view.AltScreen = true
	return view
}

func (m *Model) Update(msg tea.Msg) (tea.Model, tea.Cmd) {
	switch msg := msg.(type) {
	case tea.WindowSizeMsg:
		m.U.W, m.U.H = msg.Width, msg.Height
		if !m.ready {
			m.ready = true
			m.Send(proto.Request{Type: "ready", V: proto.Version, W: msg.Width, H: msg.Height})
		}
	case *proto.Hello:
		// Said again when another run is shown: what was drawn and logged was the last one's.
		m.S.Hello = *msg
		m.S.Log, m.S.Views, m.S.Detail = nil, map[int]proto.ViewFrame{}, nil
		m.U.LogScroll = 0
	case *proto.Status:
		// A new wave, an incomplete reading and a drawing learned are each lit for a moment.
		if m.S.Status.Wave != nil && msg.Wave != nil && *m.S.Status.Wave != *msg.Wave {
			m.light("title", 400*time.Millisecond)
		}
		if msg.Incomplete > m.S.Status.Incomplete {
			m.light("count", 900*time.Millisecond)
		}
		if msg.Learned > m.S.Status.Learned {
			m.light("learned", 900*time.Millisecond)
		}
		// Another battle or run is shown: the frames kept are of the one before.
		if msg.Scope != m.S.Status.Scope {
			m.S.Views, m.S.Detail = map[int]proto.ViewFrame{}, nil
		}
		m.S.Status = *msg
	case *proto.Panels:
		m.S.Panels = *msg
	case *proto.ViewFrame:
		m.S.Views[msg.Show.View] = *msg
		// The answer to the newest asking says what the numbers asked for came to.
		if msg.Show.Seq == m.seq {
			m.U.Capture, m.U.InfoType, m.U.TrendSection, m.U.Pick = msg.Show.Capture, msg.Show.InfoType, msg.Show.TrendSection, msg.Show.Pick
			if m.U.Detail >= 0 {
				m.U.Detail = msg.Show.Detail
			}
			m.asked = m.U.Show(&m.S)
		}
	case *proto.Detail:
		m.S.Detail = msg
	case *proto.Log:
		m.S.AddLog(&m.U, msg.Lines)
	// From the Mac agent, under --agent: how it stands, and its own log.
	case *proto.AgentState:
		m.S.SetAgentState(&m.U, *msg)
	case *proto.AgentLog:
		m.S.AddAgentLog(msg.Lines)
	case Bye, LinkClosed:
		return m, tea.Quit
	case tick:
		m.ticking = false
		m.U.Spin++
		now := time.Now()
		for name, until := range m.lit {
			if now.After(until) {
				delete(m.lit, name)
				delete(m.U.Lit, name)
			}
		}
	case tea.KeyPressMsg:
		m.key(msg.String())
	}
	m.ask()
	return m, m.next()
}

func (m *Model) light(name string, span time.Duration) {
	if !m.S.Hello.Motion {
		return
	}
	if m.U.Lit == nil {
		m.U.Lit = map[string]bool{}
	}
	m.U.Lit[name] = true
	m.lit[name] = time.Now().Add(span)
}

// next keeps a clock going while something on the screen moves, and only then.
func (m *Model) next() tea.Cmd {
	moving := len(m.lit) > 0 || (m.S.Hello.Motion && !m.S.Status.HasWaves)
	if !moving || m.ticking {
		return nil
	}
	m.ticking = true
	return tea.Tick(100*time.Millisecond, func(at time.Time) tea.Msg { return tick(at) })
}

// ask tells the capture tool which view to send, when that has changed.
func (m *Model) ask() {
	if !m.ready || len(m.S.Hello.Groups) == 0 {
		return
	}
	want := m.U.Show(&m.S)
	if m.seq > 0 && want == m.asked {
		return
	}
	m.seq++
	m.asked = want
	want.Seq = m.seq
	m.Send(proto.Request{Type: "show", Show: &want})
}

func (m *Model) choose(view int) {
	m.U.Chosen = &view
	m.U.Detail = -1
}

func (m *Model) key(key string) {
	s, u := &m.S, &m.U
	stop := key == "q" || key == "ctrl+c"
	// Any key puts the help away; q still stops.
	if u.ShowHelp {
		u.ShowHelp = false
		if stop {
			m.Send(proto.Request{Type: "cmd", Name: "stop"})
		}
		return
	}
	if stop {
		// (Under the agent, the agent says what a stop is: the capture's, or with none its own.)
		m.Send(proto.Request{Type: "cmd", Name: "stop"})
		return
	}
	if key == "?" {
		u.ShowHelp = true
		return
	}
	views := s.views()
	if len(views) == 0 {
		return
	}
	view := u.View(s)
	g, v := s.place(view)
	current := s.viewName(view)
	at := 0
	for index, each := range views {
		if each.ID == view {
			at = index
		}
	}
	l := Compute(u.W, u.H-stripRows(s, u.H), s.Status.HasWaves, u.LogFilter, u.LogFilterChosen, s.Agent)
	scroll := func(by int) {
		u.LogScroll = min(max(0, len(s.ShownLog(u.LogFilter))-l.LogRows), max(0, u.LogScroll+by))
	}
	if len(key) == 1 && key[0] >= '1' && int(key[0]-'1') < len(s.Hello.Groups) {
		// A group's key shows its first view; pressed again, the next of its views.
		group := s.Hello.Groups[int(key[0]-'1')]
		switch {
		case int(key[0]-'1') == g && current.Inner > 1 && len(group.Views) == 1:
			u.Capture = (u.Capture + 1) % current.Inner
		case int(key[0]-'1') == g:
			m.choose(group.Views[(v+1)%len(group.Views)].ID)
		default:
			m.choose(group.Views[0].ID)
			if group.Views[0].Inner > 1 {
				u.Capture = 0
			}
		}
		u.Detail = -1
		return
	}
	switch key {
	case "l":
		// Everything, then only the votes and the training, then off.
		u.LogFilter = (u.LogFilter + 1) % 3
		u.LogFilterChosen = true
		u.LogScroll = 0
	case "d":
		if u.Detail >= 0 {
			u.Detail = -1
		} else if s.Status.HasWaves {
			u.Detail = 0
			s.Detail = nil
		}
	// In a wave's table these step through the waves; in a view with pages, types or
	// sections of its own, through those.
	case ",", ".":
		step := 1
		if key == "," {
			step = -1
		}
		switch {
		case u.Detail >= 0:
			u.Detail = max(0, u.Detail-step)
		case current.Steps == "page":
			u.SweepPage = min(max(0, SectionPageCount(s, u)-1), max(0, u.SweepPage+step))
		case current.Steps == "type":
			u.InfoType += step
		case current.Steps == "section":
			u.TrendSection = max(0, u.TrendSection+step)
		case current.Steps == "pick":
			u.Pick = max(0, u.Pick+step)
		}
	// Another battle of the run, another run, the row picked opened, and back to the capture.
	case "[":
		m.Send(proto.Request{Type: "cmd", Name: "battleBefore"})
	case "]":
		m.Send(proto.Request{Type: "cmd", Name: "battleAfter"})
	case "{":
		m.Send(proto.Request{Type: "cmd", Name: "runBefore"})
	case "}":
		m.Send(proto.Request{Type: "cmd", Name: "runAfter"})
	case "enter":
		if current.Steps == "pick" && u.Detail < 0 {
			// The row is said with the asking, so the two cannot cross.
			show := u.Show(s)
			m.Send(proto.Request{Type: "cmd", Name: "open", Show: &show})
		}
	case "r":
		m.Send(proto.Request{Type: "cmd", Name: "home"})
	case "p":
		m.Send(proto.Request{Type: "cmd", Name: "pause"})
	case "u":
		m.Send(proto.Request{Type: "cmd", Name: "resume"})
	case "e":
		m.Send(proto.Request{Type: "cmd", Name: "replayEnd"})
	case "space", " ":
		m.Send(proto.Request{Type: "cmd", Name: "replayPause"})
	case "esc":
		u.Detail = -1
	case "up":
		scroll(1)
	case "down":
		scroll(-1)
	case "pgup":
		scroll(max(1, l.LogRows-1))
	case "pgdown":
		scroll(-max(1, l.LogRows-1))
	case "home":
		scroll(len(s.ShownLog(u.LogFilter)))
	case "end":
		u.LogScroll = 0
	case "tab":
		m.choose(views[(at+1)%len(views)].ID)
	case "right":
		// Inside a view with graphs of its own the arrows go through them before moving on.
		if current.Inner > 1 && u.Capture < current.Inner-1 {
			u.Capture++
		} else {
			next := views[(at+1)%len(views)]
			m.choose(next.ID)
			u.Capture = 0
		}
		u.Detail = -1
	case "left":
		if current.Inner > 1 && u.Capture > 0 {
			u.Capture--
		} else {
			before := views[(at+len(views)-1)%len(views)]
			m.choose(before.ID)
			u.Capture = max(0, before.Inner-1)
		}
		u.Detail = -1
	}
}
