package ui

import (
	"bufio"
	"flag"
	"fmt"
	"os"
	"strings"
	"testing"

	"github.com/charmbracelet/x/ansi"

	"towercollect/dashboard/internal/proto"
)

var update = flag.Bool("update", false, "write the golden files again")

// fixture is ../../testdata/play320.ndjson: what the capture tool sends for a made-up battle
// (Tests/TowerCollectTests/ProtocolTests.swift writes it). each is called at every line that
// asks for a drawing, with the state and the look the lines before it left.
func fixture(t *testing.T, width, height int, each func(*State, *UI)) {
	t.Helper()
	file, err := os.Open("../../testdata/play320.ndjson")
	if err != nil {
		t.Fatal(err)
	}
	defer file.Close()
	state := State{Views: map[int]proto.ViewFrame{}}
	look := NewUI(width, height)
	reader := bufio.NewReaderSize(file, 1<<20)
	for {
		line, err := reader.ReadBytes('\n')
		if len(line) > 1 {
			// Strict: a field the capture tool sends and this side does not know is a mistake.
			kind, message, problem := proto.Decode(line, true)
			if problem != nil {
				t.Fatalf("a %q line does not decode: %v", kind, problem)
			}
			switch message := message.(type) {
			case *proto.Hello:
				state.Hello = *message
			case *proto.Status:
				state.Status = *message
			case *proto.Panels:
				state.Panels = *message
			case *proto.ViewFrame:
				state.Views[message.Show.View] = *message
				view := message.Show.View
				look.Chosen, look.Capture = &view, message.Show.Capture
			case *proto.Log:
				state.AddLog(&look, message.Lines)
			}
			if kind == "render" {
				each(&state, &look)
			}
		}
		if err != nil {
			return
		}
	}
}

func TestTheFixtureSpeaksThisVersion(t *testing.T) {
	drawn := 0
	fixture(t, 120, 34, func(s *State, u *UI) {
		drawn++
		if s.Hello.V != proto.Version {
			t.Fatalf("the fixture is version %d, this dashboard %d", s.Hello.V, proto.Version)
		}
	})
	if drawn < 16 {
		t.Fatalf("the fixture asks for %d drawings; there are 16 views and more", drawn)
	}
}

func TestEveryViewFitsItsTerminal(t *testing.T) {
	// 80 by 24 did not fit before: the layout now gives things up until it does.
	for _, size := range [][2]int{{120, 34}, {150, 44}, {190, 60}, {80, 30}, {80, 48}, {80, 24}, {60, 16}, {240, 70}} {
		width, height := size[0], size[1]
		fixture(t, width, height, func(s *State, u *UI) {
			name := fmt.Sprintf("%dx%d view %d/%d", width, height, u.View(s), u.Capture)
			lines := strings.Split(ansi.Strip(Render(s, u)), "\n")
			if len(lines) != height {
				t.Errorf("%s: %d rows", name, len(lines))
			}
			for row, line := range lines {
				if cells(line) != width {
					t.Errorf("%s: row %d is %d cells: %q", name, row, cells(line), line)
				}
			}
			text := strings.Join(lines, "\n")
			for _, wanted := range []string{"THIS WAVE", "TOTAL ENEMIES", "EVENTS", "Tier 1 · Wave 320"} {
				if !strings.Contains(text, wanted) {
					t.Errorf("%s: no %q", name, wanted)
				}
			}
			if !strings.Contains(lines[len(lines)-1], "q stop") {
				t.Errorf("%s: the footer has no keys: %q", name, lines[len(lines)-1])
			}
		})
	}
}

func TestTheViewsSayWhatTheyAreOf(t *testing.T) {
	// The view's number to something its drawing must say, at a size with room for it.
	wanted := map[int][]string{
		0:  {"Enemies added per wave", "━━ enemies added", "wave 1 ", " wave 319"},
		1:  {"per unit of the panel's spawn rate", "run so far"},
		3:  {"against the panel's chance", "█", "◆"},
		4:  {"The run by the hundred waves", "301–400"},
		5:  {"Spawn chance by wave", "Fast 10%"},
		10: {"preset Farm", "Damage", "+34"},
		11: {"+5 gems this run"},
		12: {"The whole STATS list as written, at wave 320: pass 2", "Battle Report", "Damage Dealt"},
		13: {"section 1 of 3", "Coins Earned", "544.82M"},
		14: {"battle 2 of 2 is shown", "1–320", "1–12", "at wave 13, Boss", "▸"},
		15: {"1 of 6", "How each wave was read"},
		16: {"the run so far", "battle by battle", "546.02M", "coins an hour", "1 ended"},
		17: {"Coins an hour of real time, battle by battle", "best: battle 2", "battle 1 ", " battle 2", "1 of 4: coins an hour"},
		18: {"no other runs are known here"},
	}
	fixture(t, 150, 44, func(s *State, u *UI) {
		if u.Capture != 0 {
			return
		}
		text := ansi.Strip(Render(s, u))
		for _, piece := range wanted[u.View(s)] {
			if !strings.Contains(text, piece) {
				t.Errorf("view %d: no %q", u.View(s), piece)
			}
		}
		// A figure the STATS list was misread in is not shown as a row every pass had.
		if u.View(s) == 12 && strings.Contains(text, "Damage Farned") {
			t.Errorf("a row only one pass had is shown")
		}
	})
}

func TestTheFirstViewIsAsItWas(t *testing.T) {
	first := true
	fixture(t, 120, 34, func(s *State, u *UI) {
		if !first {
			return
		}
		first = false
		got := ansi.Strip(Render(s, u)) + "\n"
		path := "testdata/first-view-120x34.golden"
		if *update {
			os.MkdirAll("testdata", 0o755)
			os.WriteFile(path, []byte(got), 0o644)
		}
		kept, err := os.ReadFile(path)
		if err != nil {
			t.Fatalf("%v (go test ./... -update writes it)", err)
		}
		if got != string(kept) {
			t.Errorf("the first view at 120x34 has changed (go test ./... -update if it was meant to):\n%s", got)
		}
	})
}

func TestTheLayoutNeverAsksForMoreRowsThanThereAre(t *testing.T) {
	for width := 60; width <= 240; width += 3 {
		for height := 16; height <= 80; height++ {
			for _, hasWaves := range []bool{true, false} {
				for filter := LogAll; filter <= LogOff; filter++ {
					for _, chosen := range []bool{true, false} {
						l := Compute(width, height, hasWaves, filter, chosen)
						if l.TooSmall {
							t.Fatalf("%dx%d is said to be too small", width, height)
						}
						if l.used() != height {
							t.Fatalf("%dx%d (waves %v, log %d/%v): %d rows are asked for: %+v", width, height, hasWaves, filter, chosen, l.used(), l)
						}
						if l.GraphRows < 3 || l.BottomRows < 2 || l.Left+l.Right > width+width || (l.Wide && l.Left+1+l.Right != width) {
							t.Fatalf("%dx%d: %+v", width, height, l)
						}
						if l.LogOn && (!hasWaves || filter == LogOff) {
							t.Fatalf("%dx%d: the log is on when it is off: %+v", width, height, l)
						}
					}
				}
			}
		}
	}
	if !Compute(59, 30, true, LogAll, false).TooSmall || !Compute(100, 15, true, LogAll, false).TooSmall {
		t.Fatal("a terminal under 60 by 16 is not said to be too small")
	}
}

func TestATooSmallTerminalSaysSo(t *testing.T) {
	fixture(t, 50, 12, func(s *State, u *UI) {
		lines := strings.Split(ansi.Strip(Render(s, u)), "\n")
		if len(lines) != 12 || !strings.Contains(lines[1], "needs 60 by 16") {
			t.Fatalf("%q", lines)
		}
	})
}

func TestAStripCellTakesTheWorstOfItsWaves(t *testing.T) {
	states := make([]int, 400)
	states[10], states[200], states[399] = 1, 2, 4
	block := proto.Block{K: "strip", Title: "How each wave was read", From: 1, To: 400, Strip: []proto.StripRow{{Label: "Wave Info", States: states}}}
	lines := strip(&block, 114)
	text := ansi.Strip(strings.Join(lines, "\n"))
	// 400 waves in 100 cells: four waves to a cell.
	if !strings.Contains(text, "a cell is 4 waves") {
		t.Fatalf("%s", text)
	}
	row := []rune(strings.TrimPrefix(ansi.Strip(lines[1]), " Wave Info "))
	if len(row) != 100 || row[2] != '▒' || row[50] != '×' || row[99] != '█' {
		t.Fatalf("%q", string(row))
	}
	// The counts are by wave, not by cell; a skipped wave is said only when there is one.
	for _, piece := range []string{"█ 397 by glyph", "▒ 1 by vote", "× 1 incomplete", "· 0 no reading", "╌ 1 skipped"} {
		if !strings.Contains(text, piece) {
			t.Errorf("no %q in %s", piece, text)
		}
	}
}

func TestATableKeepsItsNewestRowsAndLeavesOutWhatDoesNotFit(t *testing.T) {
	rows := []proto.Row{}
	for index := 1; index <= 9; index++ {
		rows = append(rows, proto.Row{Cells: []proto.Span{{T: fmt.Sprint(index)}, {T: "coins"}}, Tail: []proto.Span{{T: "  tail"}}})
	}
	tab := proto.Table{Cols: []proto.Column{{Title: "wave", W: 6, Right: true}, {Title: "coins", W: 8, Right: true, Min: 78}}, Rows: rows, Keep: "tail", TailTitle: "  why"}
	narrow := ansi.Strip(strings.Join(table(&tab, 60, 4, 0), "\n"))
	if strings.Contains(narrow, "coins") || !strings.Contains(narrow, "     9  tail") || strings.Contains(narrow, "     6") || !strings.Contains(narrow, "  wave  why") {
		t.Fatalf("%q", narrow)
	}
	tab.Keep = "head"
	wide := ansi.Strip(strings.Join(table(&tab, 80, 4, 0), "\n"))
	if !strings.Contains(wide, "     1   coins  tail") || strings.Contains(wide, "     4") {
		t.Fatalf("%q", wide)
	}
}

func TestTheLogPanelStaysWhereItWasScrolledTo(t *testing.T) {
	state := State{Views: map[int]proto.ViewFrame{}}
	look := NewUI(120, 40)
	line := func(id int, kind string) proto.LogLine {
		return proto.LogLine{ID: id, Kind: kind, Text: fmt.Sprint("line ", id)}
	}
	for id := 0; id < 50; id++ {
		state.AddLog(&look, []proto.LogLine{line(id, "note")})
	}
	look.LogScroll = 5
	state.AddLog(&look, []proto.LogLine{line(50, "note"), line(51, "vote")})
	if look.LogScroll != 7 {
		t.Fatalf("scrolled to %d", look.LogScroll)
	}
	// Under the readers' filter only a reader's line moves it.
	look.LogFilter = LogReaders
	state.AddLog(&look, []proto.LogLine{line(52, "note"), line(53, "learned")})
	if look.LogScroll != 8 || len(state.ShownLog(LogReaders)) != 2 {
		t.Fatalf("scrolled to %d, %d shown", look.LogScroll, len(state.ShownLog(LogReaders)))
	}
	state.Hello.LogLimit = 10
	state.AddLog(&look, []proto.LogLine{line(54, "note")})
	if len(state.Log) != 10 || state.Log[9].ID != 54 {
		t.Fatalf("%d lines kept", len(state.Log))
	}
}

func TestTheRunStripNamesEveryRunAndMarksTheOneShown(t *testing.T) {
	state := State{Status: proto.Status{Runs: []proto.RunTab{{Name: "12-05 12:13"}, {Name: "12-05 23:51", Shown: true}, {Name: "12-06 15:45", Live: true}}}}
	line := ansi.Strip(runStrip(&state, 120))
	if cells(line) != 120 || !strings.HasPrefix(line, " runs  12-05 12:13  12-05 23:51  12-06 15:45 ●") {
		t.Fatalf("%q", line)
	}
	// The run shown is a block of its own colour: its name is not written as the others are.
	drawn := runStrip(&state, 120)
	if strings.Contains(drawn, muted(" 12-05 23:51")) || !strings.Contains(drawn, muted(" 12-05 12:13")) {
		t.Fatalf("the run shown is not marked: %q", drawn)
	}
}

func TestTheRunStripKeepsTheRunShownInSightAndCountsTheRest(t *testing.T) {
	var runs []proto.RunTab
	for day := 1; day <= 30; day++ {
		runs = append(runs, proto.RunTab{Name: fmt.Sprintf("11-%02d 09:00", day), Shown: day == 17, Live: day == 30})
	}
	state := State{Status: proto.Status{Runs: runs}}
	for _, width := range []int{60, 80, 120} {
		line := ansi.Strip(runStrip(&state, width))
		if cells(line) != width || !strings.Contains(line, "11-17 09:00") || !strings.Contains(line, "‹ ") || !strings.Contains(line, " ›") {
			t.Fatalf("at %d: %q", width, line)
		}
	}
	// A short terminal keeps its rows for the panels.
	if stripRows(&state, 16) != 0 || stripRows(&state, 24) != 1 || stripRows(&State{}, 44) != 0 {
		t.Fatal("the strip's row")
	}
}

func TestATableKeepsItsPickedRowInSight(t *testing.T) {
	focus := 40
	table := proto.Table{Cols: []proto.Column{{Title: "run", W: 10}}, Focus: &focus}
	for row := 0; row < 60; row++ {
		table.Rows = append(table.Rows, proto.Row{Cells: []proto.Span{{T: fmt.Sprintf("row %d", row)}}})
	}
	text := ansi.Strip(strings.Join(tableLines(&table, 40, 8), "\n"))
	if !strings.Contains(text, "row 40") || strings.Contains(text, "row 0\n") || strings.Contains(text, "row 59") {
		t.Fatalf("%s", text)
	}
	// The last rows fill the table when the picked one is among them.
	focus = 59
	text = ansi.Strip(strings.Join(tableLines(&table, 40, 8), "\n"))
	if !strings.Contains(text, "row 59") || !strings.Contains(text, "row 53") {
		t.Fatalf("%s", text)
	}
}

func tableLines(t *proto.Table, width, rows int) []string { return table(t, width, rows, 1) }

func TestAChartSaysWhatItRunsAlong(t *testing.T) {
	block := proto.Block{K: "chart", Title: "Coins an hour", X: "battle", From: 1, To: 5,
		Series: []proto.Series{{Name: "coins", C: "fast", Pts: [][]float64{{1, 2}, {2, 3}, {5, 9}}}}}
	text := ansi.Strip(strings.Join(lineChart(&block, 80, 12), "\n"))
	if !strings.Contains(text, "battle 1 ") || !strings.Contains(text, " battle 5") || strings.Contains(text, "wave") {
		t.Fatalf("%s", text)
	}
}

func TestSixGroupsFitTheNarrowestTerminal(t *testing.T) {
	state := State{Hello: proto.Hello{Groups: []proto.GroupName{
		{Long: "Enemies", Short: "Enemy", Views: []proto.ViewName{{ID: 0, Long: "Enemies per wave", Mid: "Per wave", Short: "Wave"}}},
		{Long: "Wave Info", Short: "Info", Views: []proto.ViewName{{ID: 1, Long: "Chances", Mid: "Chances", Short: "Chance"}}},
		{Long: "Economy", Short: "Econ", Views: []proto.ViewName{{ID: 2, Long: "Coins", Mid: "Coins", Short: "Coins"}}},
		{Long: "Battle", Short: "Battle", Views: []proto.ViewName{{ID: 3, Long: "Battle stats", Mid: "Stats", Short: "Stats"}}},
		{Long: "Capture", Short: "Capt", Views: []proto.ViewName{{ID: 4, Long: "Capture", Mid: "Capture", Short: "Capt"}}},
		{Long: "Run", Short: "Run", Views: []proto.ViewName{{ID: 5, Long: "Run totals", Mid: "Totals", Short: "Totals"}, {ID: 6, Long: "Battles of the run", Mid: "Battles", Short: "Btls"}}},
	}}}
	for view := 0; view <= 6; view++ {
		chosen := view
		look := UI{W: 60, H: 24, Chosen: &chosen}
		line := ansi.Strip(tabs(&state, &look, 60))
		name := state.viewName(view).Short
		if cells(line) != 60 || !strings.Contains(line, name) || !strings.Contains(line, "6") {
			t.Fatalf("view %d: %q", view, line)
		}
	}
}

func TestAChanceWithNoNameIsDrawnInANarrowPanel(t *testing.T) {
	state := State{}
	state.Panels.ThisWave.Chances = []proto.Chance{{Name: "", Text: "12%"}, {Name: "Elite", Text: "3%", Lit: true}}
	// Too narrow for whole names: each is its first letter, and one with none has none.
	// (Sliced past its end, an empty name can panic, or give a NUL that the terminal is sent.)
	lines := thisWave(&state, 12, 3)
	if len(lines) < 2 || strings.ContainsRune(strings.Join(lines, "\n"), 0) {
		t.Fatalf("%q", lines)
	}
	if !strings.Contains(lines[1], "E") {
		t.Fatalf("%q", lines[1])
	}
}

func TestTheCardsAreALineEachOrTwoColumnsWhenTheRowsRunShort(t *testing.T) {
	cards := []proto.Card{
		{ID: "dmg", Name: "Damage", Rarity: "common", Level: 7, Max: 7, Value: "x4", Effect: "Increases tower damage by x4", Mastery: "Damage+"},
		{ID: "ws", Name: "Wave Skip", Rarity: "rare", Level: 6, Max: 7, Value: "17%", Effect: "Gain a 17% chance of skipping waves"},
		{ID: "sw", Name: "Second Wind", Rarity: "epic", Level: 2, Max: 7, Value: "15 sec", Effect: "Revive the tower"},
	}
	block := &proto.Block{K: "cards", Cards: cards}
	lines := drawBlock(&UI{}, block, 140, 10)
	if len(lines) != 3 {
		t.Fatalf("%d lines", len(lines))
	}
	first := ansi.Strip(lines[0])
	if cells(lines[0]) != 140 || !strings.HasPrefix(first, " ★★★★★★★ Damage") || !strings.Contains(first, "x4") || !strings.Contains(first, "· Damage+") {
		t.Fatalf("%q", first)
	}
	if second := ansi.Strip(lines[1]); !strings.HasPrefix(second, " ★★★★★★☆ Wave Skip") {
		t.Fatalf("%q", second)
	}
	// Two rows for three cards: two columns, every card in sight.
	lines = drawBlock(&UI{}, block, 140, 2)
	if len(lines) != 2 || !strings.Contains(ansi.Strip(lines[0]), "Second Wind") || cells(lines[0]) != 140 {
		t.Fatalf("%q", lines)
	}
	// Too narrow for two: as many as fit.
	if lines = drawBlock(&UI{}, block, 80, 2); len(lines) != 2 || strings.Contains(ansi.Strip(lines[0]), "Second Wind") {
		t.Fatalf("%q", lines)
	}
}

func TestATooWideTableNeverWidensAColumnNarrowerThanTen(t *testing.T) {
	tab := proto.Table{Cols: []proto.Column{{Title: "", W: 2}, {Title: "battle", W: 12}, {Title: "wave", W: 30, Right: true}, {Title: "coins", W: 20, Right: true}},
		Rows: []proto.Row{{Cells: []proto.Span{{T: "▸"}, {T: "T7 farm"}, {T: "605"}, {T: "1.20B"}}}}}
	lines := table(&tab, 62, 4, 0)
	text := ansi.Strip(strings.Join(lines, "\n"))
	// 64 cells asked for 62: the battle column gives way, the marker stays two cells, and the coins stay in sight.
	if !strings.Contains(text, "coins") || !strings.Contains(text, "1.20B") || !strings.HasPrefix(ansi.Strip(lines[1]), "▸ ") {
		t.Fatalf("%q", text)
	}
}

func TestTwoColumnsOfCardsLeaveNoneOutBetweenThem(t *testing.T) {
	var cards []proto.Card
	for index := 0; index < 10; index++ {
		cards = append(cards, proto.Card{ID: fmt.Sprint(index), Name: fmt.Sprintf("Card %d", index), Rarity: "common", Level: 1, Max: 7})
	}
	lines := drawBlock(&UI{}, &proto.Block{K: "cards", Cards: cards}, 140, 3)
	text := ansi.Strip(strings.Join(lines, "\n"))
	for index := 0; index < 6; index++ {
		if !strings.Contains(text, fmt.Sprintf("Card %d ", index)) {
			t.Fatalf("card %d is not shown: %q", index, text)
		}
	}
}
