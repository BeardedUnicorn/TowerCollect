package ui

// Layout is how the terminal's rows and columns are shared out.
//
// The header, the two top panels, the tabs, the rule over the bottom panels and the footer are
// fixed; everything under that is shared, so a tall terminal is filled. The log has about two
// fifths of it, the events and last waves a fifth, the view under the tabs the rest. A terminal
// too short for all of that gives things up in turn: the log, the second bottom panel, rows of
// events, the per-type rows of the totals, the lines on the run, and at last rows of the view (three at the least).
//
// Under the Mac agent (--agent) its own log is the last panel, above the footer: about a fifth of
// what is shared. It gives way after the capture's log, down to three lines, then (with the view
// down to five rows) to one, and goes only where nothing else is left to give.
type Layout struct {
	W, H        int
	Wide        bool
	Left, Right int
	// Rows of the top panels, their headings included. A compact panel is the shorter form.
	ThisRows, TotalsRows int
	GraphRows            int
	// Rows of events and of last waves under their headings.
	BottomRows int
	LogOn      bool
	LogRows    int
	// The Mac agent's log, under everything else: its lines under its heading.
	AgentOn   bool
	AgentRows int
	// The narrow layout puts LAST WAVES under EVENTS where there is the height for both.
	Stacked bool
	// Nothing fits: a card says so.
	TooSmall bool
}

const (
	thisFull, thisCompact     = 7, 4
	totalsFull, totalsCompact = 7, 3
)

// Compute shares out a terminal of w by h. hasWaves is whether the first wave has come;
// logFilter and logChosen are the log panel's setting and whether a key chose it; agentLog is
// whether the Mac agent's log has a panel of its own.
func Compute(w, h int, hasWaves bool, logFilter int, logChosen bool, agentLog bool) Layout {
	l := Layout{W: max(60, w), H: h}
	l.TooSmall = w < 60 || h < 16
	l.Wide = l.W >= 110
	if l.Wide {
		l.Left = min(60, l.W-63)
		l.Right = l.W - l.Left - 1
	} else {
		l.Left, l.Right = l.W, l.W
	}
	l.ThisRows, l.TotalsRows = thisFull, totalsFull
	if l.Wide {
		// Beside THIS WAVE there is a row for the battle so far.
		l.TotalsRows = totalsFull + 1
	}
	l.LogOn = hasWaves && logFilter != LogOff && (h >= 34 || logChosen)
	fixed := 20
	if l.Wide {
		fixed = 12
	}
	spare := max(10, h-fixed)
	if l.LogOn {
		if h < 40 {
			l.LogRows = 3
		} else {
			l.LogRows = max(5, (spare-1)*2/5)
		}
		l.BottomRows = max(4, min(12, (spare-1)/5))
	} else {
		l.BottomRows = max(3, min(12, spare*36/100))
	}
	if agentLog {
		l.AgentOn = true
		l.AgentRows = max(4, min(10, spare/5))
	}
	l.Stacked = !l.Wide && h >= 44
	l.GraphRows = max(7, spare-l.BottomRows-l.logTaken()-l.stackTaken()-l.agentTaken())

	// Too short for what the sums above ask: give things up in turn until it fits.
	steps := []func(){
		func() { l.LogOn, l.LogRows = false, 0 },
		func() { l.AgentRows = min(l.AgentRows, 3) },
		func() { l.Stacked = false },
		func() { l.BottomRows = min(l.BottomRows, 2) },
		func() { l.TotalsRows = totalsCompact },
		func() { l.ThisRows = thisCompact },
		func() { l.GraphRows = max(5, l.GraphRows-(l.used()-h)) },
		func() { l.AgentRows = min(l.AgentRows, 1) },
		func() { l.GraphRows = max(3, l.GraphRows-(l.used()-h)) },
		func() { l.AgentOn, l.AgentRows = false, 0 },
	}
	for _, step := range steps {
		if l.used() <= h {
			break
		}
		step()
	}
	// What is left over goes to the view under the tabs.
	if rest := h - l.used(); rest > 0 {
		l.GraphRows += rest
	}
	return l
}

func (l *Layout) logTaken() int {
	if l.LogOn {
		return l.LogRows + 1
	}
	return 0
}

func (l *Layout) agentTaken() int {
	if l.AgentOn {
		return l.AgentRows + 1
	}
	return 0
}

func (l *Layout) stackTaken() int {
	if l.Stacked {
		return l.BottomRows + 1
	}
	return 0
}

// top is the rows the two top panels take.
func (l *Layout) top() int {
	if l.Wide {
		return max(l.ThisRows, l.TotalsRows)
	}
	return l.ThisRows + l.TotalsRows
}

// used is every row the layout asks for: header, top panels, tabs, view, bottom panels, log,
// the agent's log, footer.
func (l *Layout) used() int {
	return 1 + l.top() + 1 + l.GraphRows + l.BottomRows + 1 + l.stackTaken() + l.logTaken() + l.agentTaken() + 1
}
