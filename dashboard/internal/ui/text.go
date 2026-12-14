package ui

import (
	"strings"

	"github.com/charmbracelet/x/ansi"

	"towercollect/dashboard/internal/proto"
	"towercollect/dashboard/internal/theme"
)

// cells is how many of the terminal's cells a string takes, its colours not counted.
func cells(s string) int { return ansi.StringWidth(s) }

// fit is plain text in exactly width cells: cut with an ellipsis where it is longer, padded on
// the right (or, for a figure, on the left) where it is shorter.
func fit(text string, width int, right bool) string {
	if width <= 0 {
		return ""
	}
	if cells(text) > width {
		if width > 1 {
			text = ansi.Truncate(text, width-1, "") + "…"
		} else {
			text = ansi.Truncate(text, width, "")
		}
	}
	gap := strings.Repeat(" ", max(0, width-cells(text)))
	if right {
		return gap + text
	}
	return text + gap
}

// pad is a coloured line in exactly width cells.
func pad(line string, width int) string {
	if cells(line) > width {
		line = ansi.Truncate(line, width, "")
	}
	return line + strings.Repeat(" ", max(0, width-cells(line)))
}

// box is lines as exactly height rows of exactly width cells.
func box(lines []string, width, height int) []string {
	out := make([]string, height)
	for row := range out {
		if row < len(lines) {
			out[row] = pad(lines[row], width)
		} else {
			out[row] = strings.Repeat(" ", width)
		}
	}
	return out
}

// beside is two boxes of the same height side by side with a gap between them.
func beside(left, right []string, gap int) []string {
	out := make([]string, max(len(left), len(right)))
	for row := range out {
		var a, b string
		if row < len(left) {
			a = left[row]
		}
		if row < len(right) {
			b = right[row]
		}
		out[row] = a + strings.Repeat(" ", gap) + b
	}
	return out
}

func ink(text, colour string) string     { return theme.Ink(text, colour, false) }
func boldInk(text, colour string) string { return theme.Ink(text, colour, true) }
func muted(text string) string           { return theme.Ink(text, "muted", false) }

// spans is a run of pieces as one coloured string.
func spans(pieces []proto.Span) string {
	var b strings.Builder
	for _, piece := range pieces {
		b.WriteString(theme.Ink(piece.T, piece.C, piece.B))
	}
	return b.String()
}

// rule is a section's heading on a rule: "─ THIS WAVE ───────". A note is something the
// reader should not miss about the section, written after its title.
func rule(title string, width int, note string) string {
	line := ink("─ ", "rule") + boldInk(title, "accent")
	if note != "" {
		line += boldInk(" · "+note, "warn")
	}
	return pad(line+ink(" "+strings.Repeat("─", max(0, width-cells(line)-1)), "rule"), width)
}

// table is a table in at most rows rows, its heading among them, indented by indent cells.
// A column whose Min is over the width is left out; where the columns are still too many for
// the width, the first column of words gives way.
func table(t *proto.Table, width, rows, indent int) []string {
	type column struct {
		proto.Column
		index int
	}
	var cols []column
	total := indent
	for index, col := range t.Cols {
		if col.Min > 0 && width < col.Min {
			continue
		}
		cols = append(cols, column{col, index})
		total += col.W
	}
	// The columns of words give way, the first first, each down to ten cells (one already
	// narrower, a marker's two, is left as it is: it was once widened to ten).
	for index := range cols {
		if total <= width {
			break
		}
		if !cols[index].Right {
			narrower := max(min(10, cols[index].W), cols[index].W-(total-width))
			total -= cols[index].W - narrower
			cols[index].W = narrower
		}
	}
	lead := strings.Repeat(" ", indent)
	var head strings.Builder
	head.WriteString(lead)
	for _, col := range cols {
		colour := col.C
		if colour == "" {
			colour = "muted"
		}
		head.WriteString(ink(fit(col.Title, col.W, col.Right), colour))
	}
	head.WriteString(muted(t.TailTitle))
	out := []string{pad(head.String(), width)}

	shown := t.Rows
	if room := max(0, rows-1); len(shown) > room {
		switch {
		case t.Focus != nil:
			// The picked row stays in sight, in the middle where there are rows either side.
			start := min(max(0, *t.Focus-room/2), len(shown)-room)
			shown = shown[start : start+room]
		case t.Keep == "tail":
			shown = shown[len(shown)-room:]
		default:
			shown = shown[:room]
		}
	}
	for _, row := range shown {
		var b strings.Builder
		b.WriteString(lead)
		for _, col := range cols {
			if col.index < len(row.Cells) {
				cell := row.Cells[col.index]
				b.WriteString(theme.Ink(fit(cell.T, col.W, col.Right), cell.C, cell.B))
			} else {
				b.WriteString(strings.Repeat(" ", col.W))
			}
		}
		b.WriteString(spans(row.Tail))
		out = append(out, pad(b.String(), width))
	}
	if len(t.Rows) == 0 && t.Empty != "" && rows > 1 {
		out = append(out, pad(lead+muted(t.Empty), width))
	}
	return out
}
