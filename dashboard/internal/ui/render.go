package ui

import (
	"fmt"
	"strings"

	"charm.land/lipgloss/v2"

	"towercollect/dashboard/internal/chart"
	"towercollect/dashboard/internal/proto"
	"towercollect/dashboard/internal/theme"
)

// Render is the whole dashboard as text: u.H rows of u.W cells.
func Render(s *State, u *UI) string {
	strip := stripRows(s, u.H)
	l := Compute(u.W, u.H-strip, s.Status.HasWaves, u.LogFilter, u.LogFilterChosen, s.Agent)
	if l.TooSmall {
		return strings.Join(box([]string{
			boldInk(" TowerCollect", "accent"),
			ink(fmt.Sprintf(" %d by %d: it needs 60 by 16.", u.W, u.H), "warn"),
			muted(" Make the terminal larger, or q to stop."),
		}, max(1, u.W), max(1, u.H)), "\n")
	}
	w := l.W
	var lines []string
	if strip > 0 {
		lines = append(lines, runStrip(s, w))
	}
	switch {
	case s.Idle():
		// The agent with no capture to show: its header, and its log filling the rest.
		lines = append(lines, header(&State{Status: s.agentStatus()}, u, w))
		if u.ShowHelp {
			lines = append(lines, help(s, w)...)
		}
		lines = withAgentLog(s, lines, w, u.H-1)
	case !s.Status.HasWaves:
		lines = append(lines, header(s, u, w))
		lines = append(lines, setUp(s, u, w)...)
		if u.ShowHelp {
			lines = append(lines, help(s, w)...)
		}
		if s.Agent {
			lines = withAgentLog(s, lines, w, u.H-1)
		}
	default:
		lines = append(lines, header(s, u, w))
		if l.Wide {
			rows := l.top()
			lines = append(lines, beside(box(thisWave(s, l.Left, l.ThisRows), l.Left, rows), box(totals(s, l.Right, l.TotalsRows, true), l.Right, rows), 1)...)
		} else {
			lines = append(lines, box(thisWave(s, w, l.ThisRows), w, l.ThisRows)...)
			lines = append(lines, box(totals(s, w, l.TotalsRows, false), w, l.TotalsRows)...)
		}
		lines = append(lines, tabs(s, u, w))
		rows := l.BottomRows + 1
		switch {
		case u.ShowHelp:
			// The keys have the rows of the panels under the view too, while they are shown.
			room := l.GraphRows + rows + l.stackTaken()
			lines = append(lines, box(help(s, w), w, room)...)
		case u.Detail >= 0 && s.Detail != nil:
			lines = append(lines, box(detail(s, w, l.GraphRows), w, l.GraphRows)...)
		default:
			lines = append(lines, box(graph(s, u, w, l.GraphRows), w, l.GraphRows)...)
		}
		switch {
		case u.ShowHelp:
			// (The keys are over them.)
		case l.Wide:
			lines = append(lines, beside(box(events(s, l.Left, rows), l.Left, rows), box(lastWaves(s, l.Right, rows), l.Right, rows), 1)...)
		default:
			lines = append(lines, box(events(s, w, rows), w, rows)...)
			if l.Stacked {
				lines = append(lines, box(lastWaves(s, w, rows), w, rows)...)
			}
		}
		if l.LogOn {
			lines = append(lines, box(logPanel(s, u, w, l.LogRows), w, l.LogRows+1)...)
		}
		if l.AgentOn {
			lines = append(lines, box(agentLogPanel(s, w, l.AgentRows), w, l.AgentRows+1)...)
		}
	}
	// The footer is the terminal's last row.
	lines = box(lines, w, max(1, u.H-1))
	lines = append(lines, footer(s, u, w))
	return strings.Join(lines, "\n")
}

// MARK: The run strip, header and footer

// stripRows is the rows the run strip takes at the top: one, where the terminal has a row for it.
func stripRows(s *State, height int) int {
	if len(s.Status.Runs) > 0 && height >= 18 {
		return 1
	}
	return 0
}

// runStrip is the terminal's first row: every run by name, oldest first, the one being shown
// as a block of the accent colour and the one being captured with a dot. Where they do not all
// fit, the ones either side of the run shown are named and the rest counted.
func runStrip(s *State, width int) string {
	runs := s.Status.Runs
	at := 0
	for index, run := range runs {
		if run.Shown {
			at = index
		}
	}
	size := func(index int) int {
		wide := cells(runs[index].Name) + 2
		if runs[index].Live {
			wide += 2
		}
		return wide
	}
	// The count of runs out of sight on a side, as it is written, and its width.
	before := func(count int) string {
		if count == 0 {
			return ""
		}
		return fmt.Sprintf("‹ %d ", count)
	}
	after := func(count int) string {
		if count == 0 {
			return ""
		}
		return fmt.Sprintf(" %d ›", count)
	}
	lead := " runs "
	room := width - cells(lead)
	from, to, used := at, at, size(at)
	fits := func(from, to, used int) bool {
		return used+cells(before(from))+cells(after(len(runs)-1-to)) <= room
	}
	for {
		grew := false
		if to+1 < len(runs) && fits(from, to+1, used+size(to+1)) {
			to++
			used += size(to)
			grew = true
		}
		if from > 0 && fits(from-1, to, used+size(from-1)) {
			from--
			used += size(from)
			grew = true
		}
		if !grew {
			break
		}
	}
	chosen := lipgloss.NewStyle().Bold(true).Foreground(theme.Color("ink")).Background(theme.Color("accent"))
	line := muted(lead) + muted(before(from))
	for index := from; index <= to; index++ {
		run := runs[index]
		dot := ""
		if run.Live {
			dot = " ●"
		}
		if run.Shown {
			line += chosen.Render(" " + run.Name + dot + " ")
		} else {
			line += muted(" "+run.Name) + ink(dot, "good") + " "
		}
	}
	return pad(line+muted(after(len(runs)-1-to)), width)
}

func header(s *State, u *UI, width int) string {
	st := &s.Status
	title := st.Title
	if title == "" {
		title = "TowerCollect"
	}
	// The title is a block of the accent colour; it brightens for a moment at a new wave.
	block := lipgloss.NewStyle().Bold(true).Foreground(theme.Color("ink")).Background(theme.Color("accent"))
	if u.Lit["title"] {
		block = block.Background(theme.Color("text"))
	}
	left := block.Render(" "+title+" ") + boldInk("  "+st.Mark+" "+st.Word, st.Tone)
	for _, fact := range st.Facts {
		left += "   " + ink(fact, "text")
	}
	folder := muted(st.Folder + " ")
	if cells(left)+1+cells(folder) > width {
		return pad(left, width)
	}
	return left + strings.Repeat(" ", width-cells(left)-cells(folder)) + folder
}

func footer(s *State, u *UI, width int) string {
	f := &s.Status.Footer
	// The keys are always shown; on a narrow terminal the counts give way to them.
	keys := "? keys · ← → view · l log · q stop "
	if s.Idle() {
		// No capture: no counts, and the keys there are.
		keys = "? keys · q stop the agent "
		return pad(strings.Repeat(" ", max(0, width-cells(keys)))+muted(keys), width)
	}
	room := width - cells(keys) - cells(f.Head) - cells(f.Count.T) - 1
	count := f.Count
	if u.Lit["count"] {
		count.B = true
	}
	line := muted(f.Head) + theme.Ink(count.T, count.C, count.B)
	if room >= cells(f.Readers)+3 {
		line += muted(" · " + f.Readers)
		room -= cells(f.Readers) + 3
	}
	if f.Learned != nil && room >= cells(f.Learned.T)+3 {
		line += muted(" · ") + theme.Ink(f.Learned.T, f.Learned.C, u.Lit["learned"])
		room -= cells(f.Learned.T) + 3
		// A vote that contradicts a drawing the matcher has is worth more room than one that waits.
		if f.Disputed != "" && room >= cells(f.Disputed)+3 {
			line += ink(" · "+f.Disputed, "warn")
			room -= cells(f.Disputed) + 3
		}
		if f.Waiting != "" && room >= cells(f.Waiting)+3 {
			line += muted(" · " + f.Waiting)
			room -= cells(f.Waiting) + 3
		}
	}
	// Gems the run has claimed, where the counts leave room.
	if f.Gems != "" && room >= cells(f.Gems)+3 {
		line += ink(" · "+f.Gems, "accent")
	}
	if cells(line)+1+cells(keys) > width {
		return pad(pad(line, max(0, width-cells(keys)))+muted(keys), width)
	}
	return line + strings.Repeat(" ", width-cells(line)-cells(keys)) + muted(keys)
}

// help is every key, over the view until any key is pressed.
func help(s *State, width int) []string {
	if s.Idle() {
		out := []string{
			pad(boldInk(" "+fit("q or Ctrl-C", 24, false), "accent")+ink("stop the agent; again to leave at once", "text"), width),
			pad(boldInk(" "+fit("?", 24, false), "accent")+ink("these keys", "text"), width),
		}
		return append(out, pad(muted(" A capture started from the phone, or with --remote, is shown here with every key of its own. Any key closes this."), width))
	}
	var groups []string
	for _, group := range s.Hello.Groups {
		groups = append(groups, strings.ToLower(group.Long))
	}
	keys := [][2]string{
		{fmt.Sprintf("1 to %d", max(1, len(s.Hello.Groups))), "choose a group of views (" + strings.Join(groups, ", ") + "); the same key again goes to the group's next view"},
		{"← →, Tab", "the view before and the view after, through every group"},
		{"d", "every row of a wave's table;  ,  and  .  step to older and newer waves; Esc closes"},
		{",  .", "Battle stats: the page before and after. Values by type: another enemy. Between passes: another section. Battles, All runs: another row"},
		{"[  ]", "the battle before and the battle after, in every view; past the newest, the battle in hand again"},
		{"{  }", "the run before and the run after (the strip at the top names them)"},
		{"Enter", "Battles: open the battle picked. All runs: open the run picked"},
		{"r", "back to the capture, or the run the dashboard opened on, and its battle in hand"},
		{"l", "the log panel: everything, only votes and training, off"},
		{"↑ ↓ PgUp PgDn Home End", "scroll the log panel"},
		{"p", "pause the capture and the game (x0.0) once the step under way ends; under --no-stats only the capture"},
		{"u", "carry on: the game set going again at its speed, and the capture with it"},
		{"space, e", "in a replay: pause, and jump to the end"},
		{"q or Ctrl-C", "stop. What has been screenshotted is read and written first; again to leave at once"},
		{"?", "these keys"},
	}
	if s.Agent {
		keys[len(keys)-2][1] = "stop the capture, which saves what it has read; the agent goes on. With none: the agent"
	}
	var out []string
	for _, key := range keys {
		out = append(out, pad(boldInk(" "+fit(key[0], 24, false), "accent")+ink(key[1], "text"), width))
	}
	said := " Everything said is also in " + s.Hello.Folder + "/capture.log"
	if s.Agent && s.AgentState.LogFile != "" {
		said += ", and the agent's own in " + s.AgentState.LogFile
	}
	return append(out, pad(muted(said+". Any key closes this."), width))
}

// detail is every row of the WAVE INFO table for one wave: the newest, or one stepped back to.
func detail(s *State, width, rows int) []string {
	d := s.Detail
	hint := muted(",  older · .  newer · d closes ")
	head := " " + spans(d.Head)
	if cells(head)+1+cells(hint) <= width {
		head += strings.Repeat(" ", width-cells(head)-cells(hint)) + hint
	}
	return append([]string{pad(head, width)}, table(&d.Table, width, rows-1, 1)...)
}

// MARK: Set-up

var spinner = []string{"⠋", "⠙", "⠹", "⠸", "⠼", "⠴", "⠦", "⠧", "⠇", "⠏"}

func setUp(s *State, u *UI, width int) []string {
	out := []string{rule("GETTING READY", width, "")}
	if s.Panels.ModeNote != "" {
		out = append(out, pad(muted("  "+s.Panels.ModeNote), width))
	}
	for _, note := range s.Panels.Notes {
		colour := "text"
		switch {
		case strings.HasPrefix(note, "✓"), strings.HasPrefix(note, "●"):
			colour = "good"
		case strings.HasPrefix(note, "!"):
			colour = "warn"
		case strings.HasPrefix(note, "✗"):
			colour = "bad"
		}
		out = append(out, pad(ink("  "+note, colour), width))
	}
	wait := "  waiting for the first wave…"
	if s.Hello.Motion && s.Status.State != "stopped" {
		wait = "  " + spinner[u.Spin%len(spinner)] + " waiting for the first wave…"
	}
	return append(out, pad(muted(wait), width))
}

// MARK: This wave

// initial is a name's first letter: nothing for a name that is empty.
func initial(name string) string {
	for _, letter := range name {
		return string(letter)
	}
	return ""
}

// thisWave is the wave's own figures in three lines and, where there are the rows, three on
// the run: what the driver will do next, what has become of the waves, and the upgrades (or
// the disk). The chances are one line, lit when one changes.
func thisWave(s *State, width, rows int) []string {
	t := &s.Panels.ThisWave
	out := []string{rule("THIS WAVE", width, "")}
	// Whole names where they fit the panel, initials where they do not.
	needed := 1
	for _, chance := range t.Chances {
		needed += cells(chance.Name) + 1 + cells(chance.Text) + 4
	}
	whole := needed <= width
	line := " "
	for _, chance := range t.Chances {
		name := chance.Name
		if !whole {
			name = initial(name)
		}
		colour := "text"
		if chance.Zero {
			colour = "muted"
		}
		line += theme.Ink(name+" ", typeColour(chance.Name), chance.Lit) + theme.Ink(chance.Text, colour, chance.Lit)
		if chance.Lit {
			line += ink(" ▲  ", "warn")
		} else {
			line += "    "
		}
	}
	out = append(out, line)

	rare := func(label, value, colour string) string {
		if value == "0%" {
			return muted(label) + muted(fit(value, 6, false))
		}
		return muted(label) + boldInk(fit(value, 6, false), colour)
	}
	boss := muted("—")
	if t.Boss {
		boss = ink("this wave", "boss")
	}
	out = append(out, rare(" elites ", t.Elites, "elite")+rare("fleets ", t.Fleets, "fleet")+muted("boss ")+boss)

	rate := theme.Ink(fit(t.Rate, 4, false), "text", false)
	if t.RateLit {
		rate = boldInk(fit(t.Rate, 4, false), "warn")
	}
	line = muted(" speed ") + theme.Ink(fit(t.Speed, 6, false), "text", t.SpeedLit) + muted("rate ") + rate + muted("skips ") + ink(t.Skips, "text")
	if t.Active != "" {
		line += muted("  active ") + ink(t.Active, "text")
	}
	out = append(out, line)
	if rows <= thisCompact {
		return out
	}
	for _, each := range t.Lines {
		line = ink(" "+fit(each.Label, 7, false), "accent")
		for index, fact := range each.Facts {
			if index > 0 {
				line += ink(" · ", "rule")
			}
			line += theme.Ink(fact.T, fact.C, fact.B)
		}
		out = append(out, line)
	}
	return out
}

// typeColour is the name of an enemy type's colour.
func typeColour(name string) string {
	switch name {
	case "Basic", "Fast", "Tank", "Ranged", "Boss", "Protector":
		return strings.ToLower(name)
	case "Vampire", "Scatter", "Ray", "Vampires", "Scatters", "Rays":
		return "elite"
	case "Saboteur", "Commander", "Overcharge":
		return "fleet"
	}
	return "boss"
}

// MARK: Total enemies

func totals(s *State, width, rows int, wide bool) []string {
	t := &s.Panels.Totals
	out := []string{rule("TOTAL ENEMIES", width, t.Note)}
	if t.None {
		return append(out, muted(" no STATS reading yet (--no-stats leaves the enemies uncounted)"))
	}
	out = append(out, boldInk(" "+fit(t.Total, 10, false)+" ", "text")+boldInk(fit(t.Gain, 22, false), "good")+muted(t.Ratio))
	if rows <= totalsCompact {
		// A short terminal has the four types on one line.
		line := " "
		for _, row := range t.Rows {
			line += ink(row.Name+" ", typeColour(row.Name)) + ink(row.Count, "text") + muted(" "+row.Share) + "   "
		}
		return append(out, line)
	}
	spark := max(6, width-38)
	for _, row := range t.Rows {
		out = append(out, ink(" "+fit(row.Name, 7, false), typeColour(row.Name))+ink(fit(row.Count, 10, true), "text")+
			muted(fit(row.Share, 8, true))+ink(fit(row.Gain, 7, true), "good")+"  "+chart.Sparkline(row.Spark, spark, typeColour(row.Name)))
	}
	out = append(out, muted(" "+t.Others))
	// The battle so far has a row beside THIS WAVE on a wide terminal; a narrow one has the
	// Battle stats view.
	if wide && t.Report != "" {
		out = append(out, muted(" "+t.Report))
	}
	return out
}

// MARK: Tabs

// tabs is the tab bar: every group with its key, then the views of the group that is showing.
// The longest names the width has room for are used; where even the short ones do not fit,
// only the view that is showing is named, with its place among the group's.
func tabs(s *State, u *UI, width int) string {
	groups := s.Hello.Groups
	if len(groups) == 0 {
		return pad(ink("─", "rule"), width)
	}
	view := u.View(s)
	g, v := s.place(view)
	views := groups[g].Views
	needed := func(groupNames, viewNames []string) int {
		total := 2 + 3 + 2
		for _, name := range groupNames {
			total += cells(name) + 5
		}
		for _, name := range viewNames {
			total += cells(name) + 3
		}
		return total
	}
	var long, short []string
	for _, group := range groups {
		long, short = append(long, group.Long), append(short, group.Short)
	}
	var viewSets [3][]string
	for _, each := range views {
		viewSets[0], viewSets[1], viewSets[2] = append(viewSets[0], each.Long), append(viewSets[1], each.Mid), append(viewSets[2], each.Short)
	}
	groupNames, viewNames := short, []string(nil)
	for _, names := range [][]string{long, short} {
		for _, set := range viewSets {
			if viewNames == nil && needed(names, set) <= width {
				groupNames, viewNames = names, set
			}
		}
	}
	if viewNames == nil {
		viewNames = make([]string, len(views))
		viewNames[v] = views[v].Short
		if len(views) > 1 {
			viewNames[v] += fmt.Sprintf(" %d/%d", v+1, len(views))
		}
		// Where even that is too wide, only the group that is showing is named: the rest
		// are their keys.
		if needed(groupNames, []string{viewNames[v]}) > width {
			groupNames = make([]string, len(groups))
			groupNames[g] = short[g]
		}
	}
	chosen := lipgloss.NewStyle().Bold(true).Foreground(theme.Color("ink")).Background(theme.Color("accent"))
	line := ink("─", "rule")
	for index, name := range groupNames {
		if index == g {
			line += " " + chosen.Render(fmt.Sprintf(" %d %s ", index+1, name))
		} else {
			line += strings.TrimRight(ink(fmt.Sprintf("  %d ", index+1), "accent")+muted(name), " ")
		}
	}
	line += ink("  │", "rule")
	for index, name := range viewNames {
		switch {
		case index == v:
			line += boldInk("  "+name, "accent")
		case name != "":
			line += muted("  " + name)
		}
	}
	if views[v].Inner > 1 {
		line += muted(fmt.Sprintf("  %d/%d", u.Capture+1, views[v].Inner))
	}
	return pad(line, width)
}

// MARK: Events and last waves

func events(s *State, width, rows int) []string {
	out := []string{rule("EVENTS", width, "")}
	if len(s.Panels.Events) == 0 {
		return append(out, muted(" nothing has changed yet"))
	}
	for index, event := range s.Panels.Events {
		if index >= rows-1 {
			break
		}
		colour := "good"
		switch event.Kind {
		case "problem":
			colour = "bad"
		case "warning":
			colour = "warn"
		case "change":
			colour = "accent"
		case "game":
			colour = "tank"
		}
		line := ink(" ● ", colour)
		if event.Wave != nil {
			line += muted(fmt.Sprintf("W%d ", *event.Wave))
		}
		out = append(out, line+ink(event.Text, "text"))
	}
	return out
}

func lastWaves(s *State, width, rows int) []string {
	return append([]string{rule("LAST WAVES", width, "")}, table(&s.Panels.LastWaves, width, rows-1, 0)...)
}

// MARK: Log

// logPanel is the tail of the log: every line the tool says, as capture.log has it. `l`
// narrows it to the lines about the readers.
func logPanel(s *State, u *UI, width, rows int) []string {
	all := s.ShownLog(u.LogFilter)
	scroll := min(u.LogScroll, max(0, len(all)-rows))
	end := len(all) - scroll
	lines := all[max(0, end-rows):end]
	title := "LOG · everything"
	if u.LogFilter == LogReaders {
		title = "LOG · votes and training only"
	}
	place := "no lines yet"
	if len(all) > 0 {
		place = fmt.Sprintf("lines %d–%d of %d", max(1, end-rows+1), end, len(all))
		if scroll > 0 {
			place += " (scrolled back)"
		}
	}
	folder := s.Hello.Folder
	if cut := strings.LastIndex(folder, "/"); cut >= 0 {
		folder = folder[cut+1:]
	}
	info := " " + place + " · l filter · ↑↓ scroll · " + folder + "/capture.log "
	colour := "muted"
	if scroll > 0 {
		colour = "warn"
	}
	head := ink("─ ", "rule") + boldInk(title, "accent") + ink(" "+strings.Repeat("─", max(1, width-cells(title)-cells(info)-4))+" ", "rule") + ink(info, colour)
	out := []string{pad(head, width)}
	for _, line := range lines {
		out = append(out, logLine(line))
	}
	return out
}

func logLine(line proto.LogLine) string {
	text := line.Text
	if strings.HasPrefix(text, "          ") {
		text = text[8:]
	}
	switch line.Kind {
	case "wave":
		// The readers are named last on a wave's line: light them when a vote was needed.
		if cut := strings.LastIndex(text, " │ "); cut >= 0 {
			tail := text[cut+len(" │ "):]
			colour := "muted"
			switch {
			case strings.Contains(tail, "incomplete"):
				colour = "bad"
			case strings.Contains(tail, "vote"), strings.Contains(tail, "▲"):
				colour = "warn"
			}
			return ink(" "+text[:cut+len(" │ ")], "text") + ink(tail, colour)
		}
		return ink(" "+text, "text")
	case "learned":
		return boldInk(" "+text, "good")
	case "vote", "warning":
		return ink(" "+text, "warn")
	case "problem":
		return ink(" "+text, "bad")
	}
	return muted(" " + text)
}

// MARK: The Mac agent's log

// agentStatus is the header the agent asks for while there is no capture to show.
func (s *State) agentStatus() proto.Status {
	a := &s.AgentState
	title := a.Title
	if title == "" {
		title = "TowerCollect agent"
	}
	return proto.Status{Title: title, Mark: a.Mark, Word: a.Word, Tone: a.Tone, Facts: a.Facts}
}

// withAgentLog is lines with the agent's log under them, filling height rows: at least three
// of its lines, the lines above giving way to them where there is not the room.
func withAgentLog(s *State, lines []string, width, height int) []string {
	rows := max(3, height-len(lines)-1)
	if rows+1 > height {
		rows = max(1, height-1)
	}
	above := box(lines, width, max(0, height-rows-1))
	return append(above, box(agentLogPanel(s, width, rows), width, rows+1)...)
}

// agentLogPanel is the tail of the Mac agent's own log under its heading, rows lines of it, as
// the agent's terminal printed them before it showed this dashboard.
func agentLogPanel(s *State, width, rows int) []string {
	title := "AGENT LOG"
	info := ""
	if s.AgentState.LogFile != "" {
		info = " " + s.AgentState.LogFile + " "
	}
	if cells(title)+cells(info)+6 > width {
		info = ""
	}
	head := ink("─ ", "rule") + boldInk(title, "accent") + ink(" "+strings.Repeat("─", max(1, width-cells(title)-cells(info)-3)), "rule") + muted(info)
	out := []string{pad(head, width)}
	all := s.AgentLog
	if len(all) == 0 {
		return append(out, muted("  nothing said yet"))
	}
	for _, line := range all[max(0, len(all)-rows):] {
		out = append(out, agentLine(line))
	}
	return out
}

// agentAreaColour is what the agent's terminal coloured each part of it: what a phone did cyan,
// the game and the tool that works it green, the cloud magenta.
var agentAreaColour = map[string]string{
	"phone": "ranged", "command": "ranged",
	"tool": "good", "run": "good", "capture": "good", "viewer": "good",
	"database": "boss", "push": "boss", "history": "boss", "sign-in": "boss",
}

// agentLine is one line of the agent's log: the time, a "!" for what went wrong, the part of
// the agent it is about, and what happened (in the colour of trouble when it is).
func agentLine(line proto.AgentLine) string {
	mark := " "
	text := ink(line.Text, "text")
	if line.Warn {
		mark = boldInk("!", "warn")
		text = ink(line.Text, "warn")
	}
	colour, ok := agentAreaColour[line.Area]
	if !ok {
		colour = "text"
	}
	return " " + muted(line.At) + " " + mark + " " + boldInk(fit(line.Area, 8, false), colour) + "  " + text
}
