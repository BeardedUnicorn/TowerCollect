package ui

import (
	"fmt"
	"math"
	"strings"

	"towercollect/dashboard/internal/chart"
	"towercollect/dashboard/internal/proto"
)

// graph is the view under the tabs: its blocks one under another. A line of text takes one
// row; a chart, a table or anything else that can use rows has what the lines leave.
func graph(s *State, u *UI, width, rows int) []string {
	view := u.View(s)
	frame, ok := s.Views[view]
	if !ok {
		return []string{muted(" …")}
	}
	out := stack(u, frame.Blocks, width, rows-captureLine(s, view))
	if name := s.viewName(view); name.Inner > 1 {
		// The Capture view has graphs of its own, which the arrows go through.
		inner := min(max(0, frame.Show.Capture), name.Inner-1)
		// The view's own names for its graphs; the Capture view's are in the hello.
		names := name.InnerNames
		if len(names) == 0 {
			names = s.Hello.CaptureNames
		}
		label := ""
		if inner < len(names) {
			label = ": " + names[inner]
		}
		out = append(box(out, width, max(0, rows-1)), ink(fmt.Sprintf("  ← →  %d of %d%s", inner+1, name.Inner, label), "accent"))
	}
	return out
}

func captureLine(s *State, view int) int {
	if s.viewName(view).Inner > 1 {
		return 1
	}
	return 0
}

func stack(u *UI, blocks []proto.Block, width, rows int) []string {
	texts := 0
	for _, block := range blocks {
		if block.K == "text" {
			texts++
		}
	}
	var out []string
	for index := range blocks {
		block := &blocks[index]
		if block.K == "text" {
			out = append(out, " "+spans(block.Spans))
			continue
		}
		out = append(out, drawBlock(u, block, width, max(1, rows-texts))...)
	}
	return out
}

func drawBlock(u *UI, block *proto.Block, width, rows int) []string {
	switch block.K {
	case "text":
		return []string{" " + spans(block.Spans)}
	case "chart":
		return lineChart(block, width, rows)
	case "table":
		if block.Table == nil {
			return nil
		}
		return table(block.Table, width, rows, 1)
	case "bars":
		return bars(block, width)
	case "strip":
		return strip(block, width)
	case "sections":
		return sections(u, block, width, rows)
	case "cards":
		return cardLines(block.Cards, width, rows)
	case "row":
		if len(block.Children) == 0 {
			return nil
		}
		first := min(width, block.First)
		rest := width - first - 1
		if len(block.Children) < 2 || rest < block.MinRest {
			return drawBlock(u, &block.Children[0], first, rows)
		}
		return beside(box(drawBlock(u, &block.Children[0], first, rows), first, rows), box(drawBlock(u, &block.Children[1], rest, rows), rest, rows), 1)
	}
	return nil
}

// lineChart is a chart's title, its legend, its lines, and the waves it covers.
func lineChart(block *proto.Block, width, rows int) []string {
	out := []string{muted(" " + block.Title)}
	legend := " "
	for _, series := range block.Series {
		legend += ink("━━ ", series.C) + ink(series.Name, "text") + "   "
	}
	plotRows := rows - 3
	if plotRows < 3 {
		// A short terminal has the legend in the title's place.
		plotRows = rows - 2
		out = []string{legend}
	} else {
		out = append(out, legend)
	}
	for _, line := range chart.Lines(block.Series, width-2, max(1, plotRows), block.Y, block.Zero) {
		out = append(out, " "+line)
	}
	noun := block.X
	if noun == "" {
		noun = "wave"
	}
	from, to := fmt.Sprintf("%s %d ", noun, block.From), fmt.Sprintf(" %s %d", noun, block.To)
	gutter := chart.Gutter(block.Y) + 1
	fill := max(1, width-2-gutter-cells(from)-cells(to))
	return append(out, strings.Repeat(" ", gutter)+muted(from)+ink(strings.Repeat("─", fill), "rule")+muted(to))
}

// bars is a bar to an entry, as long as its share of a hundred, with a mark where the
// baseline is.
// rarityColour is the colour a card's rarity is drawn in.
func rarityColour(rarity string) string {
	switch rarity {
	case "rare":
		return "accent"
	case "epic":
		return "elite"
	}
	return "text"
}

// cardLines is a line to each card: its level as stars, its name in its rarity's colour, its
// value, and what it does (with its mastery's name after, when it has one). The terminal has no
// pictures; the apps draw each card as a tile.
//
// Where they are more than the rows and the terminal is wide, they are set in two columns, the
// effects cut shorter: every card in sight matters more than all of one's text.
func cardLines(cards []proto.Card, width, rows int) []string {
	line := func(card proto.Card, width int) string {
		top := max(card.Max, card.Level)
		stars := ink(strings.Repeat("★", min(card.Level, top)), "warn") + ink(strings.Repeat("☆", max(0, top-card.Level)), "rule")
		text := " " + stars + " " + boldInk(fit(card.Name, 24, false), rarityColour(card.Rarity)) + " " + ink(fit(card.Value, 9, false), "text") + " " + muted(card.Effect)
		if card.Mastery != "" {
			text += ink(" · "+card.Mastery, "good")
		}
		return pad(text, width)
	}
	if rows > 0 && len(cards) > rows && width >= 120 {
		// Down the left column and on down the right: as many as the rows hold, none left out
		// between them (with more cards than two columns hold, the ones past them are not shown).
		half := min((len(cards)+1)/2, rows)
		left, right := (width-1)/2, width-1-(width-1)/2
		out := make([]string, 0, half)
		for row := 0; row < half && row < rows; row++ {
			text := line(cards[row], left)
			if row+half < len(cards) {
				text += " " + line(cards[row+half], right)
			}
			out = append(out, text)
		}
		return out
	}
	out := make([]string, 0, len(cards))
	for _, card := range cards {
		if rows > 0 && len(out) == rows {
			break
		}
		out = append(out, line(card, width))
	}
	return out
}

func bars(block *proto.Block, width int) []string {
	out := []string{muted(" " + block.Title)}
	wide := max(20, width-27)
	for _, bar := range block.Bars {
		filled := min(wide, max(0, int(math.Round(bar.Cur/100*float64(wide)))))
		mark := min(wide-1, max(0, int(math.Round(bar.Base/100*float64(wide)))))
		var b strings.Builder
		b.WriteString(ink(" "+fit(bar.Name, 10, false), bar.C))
		for cell := 0; cell < wide; {
			if cell == mark {
				b.WriteString(boldInk("◆", "text"))
				cell++
				continue
			}
			end := wide
			if cell < filled {
				end = filled
			}
			if cell < mark && mark < end {
				end = mark
			}
			if cell < filled {
				b.WriteString(ink(strings.Repeat("█", end-cell), bar.C))
			} else {
				b.WriteString(ink(strings.Repeat("░", end-cell), "rule"))
			}
			cell = end
		}
		b.WriteString(ink(fmt.Sprintf(" %5.1f", bar.Cur), "text") + muted(fmt.Sprintf("/%.1f", bar.Base)))
		out = append(out, b.String())
	}
	if block.Note != "" {
		out = append(out, muted(" "+block.Note))
	}
	return out
}

// strip is one cell for each wave (or each few waves) of the battle, a row to a reader:
// trouble shows as a stretch of colour, where it began and ended. A cell that covers several
// waves takes the worst of them; a wave skipped, by the game or by the tool, is the least of a cell's
// states.
func strip(block *proto.Block, width int) []string {
	marks := []string{"█", "▒", "×", "·", "╌"}
	names := []string{"by glyph", "by vote", "incomplete", "no reading", "skipped"}
	colours := []string{"good", "warn", "bad", "muted", "rule"}
	span := 0
	for _, row := range block.Strip {
		span = max(span, len(row.States))
	}
	if span == 0 {
		return []string{muted(" not enough readings yet")}
	}
	room := max(10, width-14)
	per := max(1, (span+room-1)/room)
	title := " " + block.Title + ": a cell is one wave"
	if per > 1 {
		title = fmt.Sprintf(" %s: a cell is %d waves and shows the worst of them", block.Title, per)
	}
	out := []string{muted(title)}
	rank := func(state int) int {
		if state == 4 {
			return -1
		}
		return state
	}
	count := 0
	for _, row := range block.Strip {
		var counts [5]int
		line := ink(" "+fit(row.Label, 10, false), "text")
		count = 0
		for from := 0; from < len(row.States); from += per {
			worst := row.States[from]
			for _, state := range row.States[from:min(len(row.States), from+per)] {
				if rank(state) > rank(worst) {
					worst = state
				}
			}
			worst = min(max(worst, 0), 4)
			line += ink(marks[worst], colours[worst])
			count++
		}
		for _, state := range row.States {
			counts[min(max(state, 0), 4)]++
		}
		out = append(out, line)
		legend := strings.Repeat(" ", 11)
		for state := 0; state < 5; state++ {
			if state == 4 && counts[state] == 0 {
				continue
			}
			colour := colours[state]
			if counts[state] == 0 {
				colour = "rule"
			} else if state == 4 {
				colour = "muted"
			}
			legend += ink(fmt.Sprintf("%s %d %s   ", marks[state], counts[state], names[state]), colour)
		}
		out = append(out, legend)
	}
	from, to := fmt.Sprintf("wave %d", block.From), fmt.Sprintf("wave %d", block.To)
	gap := max(1, min(width, 11+count)-11-cells(from)-cells(to))
	return append(out, strings.Repeat(" ", 11)+muted(from)+strings.Repeat(" ", gap)+muted(to))
}

const sectionColumn = 46

type sectionLine struct {
	heading bool
	label   string
	value   string
	odd     bool
}

// sectionPages is the whole STATS list set out in columns, a page at a time: each page is as
// many columns as the width has room for, each as tall as the view less its title.
func sectionPages(block *proto.Block, width, rows int) [][][]sectionLine {
	height := max(3, rows-1)
	columns := [][]sectionLine{{}}
	last := func() *[]sectionLine { return &columns[len(columns)-1] }
	for _, section := range block.Sections {
		// A gap before the section, and no heading left alone at the foot of a column.
		if len(*last()) > 0 {
			*last() = append(*last(), sectionLine{})
		}
		if len(*last()) > height-2 {
			columns = append(columns, nil)
		}
		*last() = append(*last(), sectionLine{heading: true, label: section.Name})
		for _, row := range section.Rows {
			if len(*last()) >= height {
				columns = append(columns, nil)
			}
			*last() = append(*last(), sectionLine{label: row.Label, value: row.Value, odd: row.Odd})
		}
	}
	perPage := max(1, width/sectionColumn)
	var pages [][][]sectionLine
	for from := 0; from < len(columns); from += perPage {
		pages = append(pages, columns[from:min(len(columns), from+perPage)])
	}
	return pages
}

func sections(u *UI, block *proto.Block, width, rows int) []string {
	pages := sectionPages(block, width, rows)
	if len(pages) == 0 {
		return nil
	}
	page := min(max(0, u.SweepPage), len(pages)-1)
	head := ""
	// The page comes first: it is what a narrow terminal must not cut off.
	if len(pages) > 1 {
		head = ink(fmt.Sprintf(" page %d of %d ( ,  . )", page+1, len(pages)), "accent")
	}
	at := ""
	if block.Wave != nil {
		at = fmt.Sprintf(", at wave %d", *block.Wave)
	}
	head += muted(fmt.Sprintf(" The whole STATS list as written%s: pass %d of this battle. A figure that was misread is lit.", at, block.Pass))
	body := make([]string, max(3, rows-1))
	for _, column := range pages[page] {
		for row := range body {
			cell := strings.Repeat(" ", sectionColumn)
			if row < len(column) {
				line := column[row]
				switch {
				case line.heading:
					cell = boldInk(" "+fit(line.label, sectionColumn-2, false), "accent") + " "
				case line.label != "" || line.value != "":
					colour := "text"
					if line.odd {
						colour = "warn"
					}
					cell = muted(" "+fit(line.label, sectionColumn-16, false)) + ink(fit(line.value, 13, true), colour) + "  "
				}
			}
			body[row] += cell
		}
	}
	return append([]string{head}, body...)
}

// SectionPageCount is how many pages the Battle stats view has at this size, for the keys
// that step through them.
func SectionPageCount(s *State, u *UI) int {
	// The rows the view is drawn in: the run strip's row is not among them (as `Render` has it).
	l := Compute(u.W, u.H-stripRows(s, u.H), s.Status.HasWaves, u.LogFilter, u.LogFilterChosen)
	frame, ok := s.Views[u.View(s)]
	if !ok {
		return 0
	}
	for index := range frame.Blocks {
		if frame.Blocks[index].K == "sections" {
			return len(sectionPages(&frame.Blocks[index], l.W, l.GraphRows))
		}
	}
	return 0
}
