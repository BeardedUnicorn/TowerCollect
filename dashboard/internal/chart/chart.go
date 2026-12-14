// Package chart draws the dashboard's charts in the terminal's own characters: line charts in
// braille (two dots across and four down to a cell), sparklines in eighth blocks.
package chart

import (
	"fmt"
	"math"
	"strings"

	"towercollect/dashboard/internal/proto"
	"towercollect/dashboard/internal/theme"
)

// Bucket squeezes a series to at most count points, each the mean of the stretch it stands
// for and placed at that stretch's first wave. (The capture tool's `buckets`.)
// A point without both its figures (a malformed frame) is left out.
func Bucket(pts [][]float64, count int) [][]float64 {
	pts = whole(pts)
	if count <= 0 || len(pts) <= count {
		return pts
	}
	out := make([][]float64, 0, count)
	for index := 0; index < count; index++ {
		from := index * len(pts) / count
		to := max(from+1, (index+1)*len(pts)/count)
		sum := 0.0
		for _, point := range pts[from:to] {
			sum += point[1]
		}
		out = append(out, []float64{pts[from][0], sum / float64(to-from)})
	}
	return out
}

// whole is the points that have both a wave and a value: the same slice when every one does.
func whole(pts [][]float64) [][]float64 {
	for index, point := range pts {
		if len(point) < 2 {
			kept := append([][]float64{}, pts[:index]...)
			for _, point := range pts[index+1:] {
				if len(point) >= 2 {
					kept = append(kept, point)
				}
			}
			return kept
		}
	}
	return pts
}

// BucketValues is Bucket for values alone.
func BucketValues(values []float64, count int) []float64 {
	if count <= 0 || len(values) <= count {
		return values
	}
	out := make([]float64, 0, count)
	for index := 0; index < count; index++ {
		from := index * len(values) / count
		to := max(from+1, (index+1)*len(values)/count)
		sum := 0.0
		for _, value := range values[from:to] {
			sum += value
		}
		out = append(out, sum/float64(to-from))
	}
	return out
}

var eighths = []rune("▁▂▃▄▅▆▇█")

// Sparkline is the values as a row of blocks, one to a cell, the tallest being the largest.
func Sparkline(values []float64, width int, colour string) string {
	if width <= 0 {
		return ""
	}
	// The newest values are the ones shown: four to a cell where there are that many.
	if len(values) > width*4 {
		values = values[len(values)-width*4:]
	}
	values = BucketValues(values, width)
	top := 0.0
	for _, value := range values {
		top = math.Max(top, value)
	}
	var b strings.Builder
	for _, value := range values {
		step := 0
		if top > 0 {
			step = int(math.Round(value / top * float64(len(eighths)-1)))
		}
		b.WriteRune(eighths[min(max(step, 0), len(eighths)-1)])
	}
	return theme.Ink(b.String(), colour, false) + strings.Repeat(" ", width-len(values))
}

// Abbreviated is a value in few characters: 1.2K, 34M, 0.75.
func Abbreviated(value float64) string {
	suffixes := []string{"", "K", "M", "B", "T", "q", "Q", "s", "S", "O", "N", "D"}
	size := math.Abs(value)
	step := 0
	for size >= 1000 && step < len(suffixes)-1 {
		size /= 1000
		step++
	}
	// Rounded as it is written: a figure that rounds up to the next place is written with fewer
	// decimals (99.96 as 100), and one that rounds to 1000 with the next letter (999999 as 1.00M).
	decimals := func(size float64) int {
		switch {
		case size >= 100:
			return 0
		case size >= 10:
			return 1
		default:
			return 2
		}
	}
	for {
		places := decimals(size)
		scale := math.Pow(10, float64(places))
		rounded := math.Round(size*scale) / scale
		if rounded >= 1000 && step < len(suffixes)-1 {
			size, step = rounded/1000, step+1
			continue
		}
		if decimals(rounded) != places && !(step == 0 && size == math.Trunc(size)) {
			size = rounded
			continue
		}
		break
	}
	sign := ""
	if value < 0 {
		sign = "-"
	}
	switch {
	case step == 0 && size == math.Trunc(size):
		return fmt.Sprintf("%s%.0f", sign, size)
	case size >= 100:
		return fmt.Sprintf("%s%.0f%s", sign, size, suffixes[step])
	case size >= 10:
		return fmt.Sprintf("%s%.1f%s", sign, size, suffixes[step])
	default:
		return fmt.Sprintf("%s%.2f%s", sign, size, suffixes[step])
	}
}

// Gutter is how many cells a chart's y axis takes on its left.
func Gutter(yMode string) int {
	if yMode == "hidden" {
		return 1
	}
	return 8
}

// Lines draws the series as lines in a box of width by height cells: the y axis and its
// figures on the left (unless yMode is "hidden"), the plot in the rest. Where two lines share
// a cell the later series shows. It returns one string to a row.
func Lines(series []proto.Series, width, height int, yMode string, zero bool) []string {
	gutter := Gutter(yMode)
	plot := width - gutter
	if plot < 2 || height < 1 {
		return make([]string, max(height, 0))
	}
	lowX, highX := math.Inf(1), math.Inf(-1)
	low, high := math.Inf(1), math.Inf(-1)
	squeezed := make([][][]float64, len(series))
	for index, line := range series {
		squeezed[index] = Bucket(line.Pts, plot)
		for _, point := range squeezed[index] {
			lowX, highX = math.Min(lowX, point[0]), math.Max(highX, point[0])
			low, high = math.Min(low, point[1]), math.Max(high, point[1])
		}
	}
	if math.IsInf(low, 0) {
		low, high, lowX, highX = 0, 1, 0, 1
	}
	if zero {
		low = math.Min(low, 0)
	}
	if high <= low {
		high = low + 1
	}
	if highX <= lowX {
		highX = lowX + 1
	}

	dotsWide, dotsHigh := plot*2, height*4
	bits := make([]uint8, plot*height)
	owner := make([]int, plot*height)
	for index := range owner {
		owner[index] = -1
	}
	set := func(x, y, who int) {
		if x < 0 || y < 0 || x >= dotsWide || y >= dotsHigh {
			return
		}
		cell := y/4*plot + x/2
		// Dots 1-2-3-7 are the left column from the top, 4-5-6-8 the right.
		bits[cell] |= [2][4]uint8{{0x01, 0x02, 0x04, 0x40}, {0x08, 0x10, 0x20, 0x80}}[x%2][y%4]
		owner[cell] = who
	}
	place := func(point []float64) (int, int) {
		x := int(math.Round((point[0] - lowX) / (highX - lowX) * float64(dotsWide-1)))
		y := int(math.Round((high - point[1]) / (high - low) * float64(dotsHigh-1)))
		return x, y
	}
	for who, pts := range squeezed {
		for index, point := range pts {
			x1, y1 := place(point)
			if index == 0 {
				set(x1, y1, who)
				continue
			}
			x0, y0 := place(pts[index-1])
			steps := max(abs(x1-x0), abs(y1-y0), 1)
			for step := 0; step <= steps; step++ {
				set(x0+(x1-x0)*step/steps, y0+(y1-y0)*step/steps, who)
			}
		}
	}

	label := func(value float64) string {
		if yMode == "percent" {
			return fmt.Sprintf("%.0f", value)
		}
		return Abbreviated(value)
	}
	// A figure at the top, the middle and the foot, where there are the rows for them.
	marks := map[int]string{0: label(high)}
	if height > 1 {
		marks[height-1] = label(low)
	}
	if height >= 5 {
		marks[height/2] = label(high - (high-low)*(float64(height/2)+0.5)/float64(height))
	}
	rule := theme.Style("rule")
	out := make([]string, height)
	for row := 0; row < height; row++ {
		var b strings.Builder
		if gutter > 1 {
			if text, ok := marks[row]; ok {
				b.WriteString(theme.Ink(fmt.Sprintf("%*s", gutter-1, clip(text, gutter-2)), "muted", false))
				b.WriteString(rule.Render("┤"))
			} else {
				b.WriteString(strings.Repeat(" ", gutter-1) + rule.Render("│"))
			}
		} else {
			b.WriteString(" ")
		}
		// Runs of one series' cells are coloured together.
		for column := 0; column < plot; {
			who := owner[row*plot+column]
			end := column
			var run strings.Builder
			for end < plot && owner[row*plot+end] == who {
				run.WriteRune(rune(0x2800 + int(bits[row*plot+end])))
				end++
			}
			if who < 0 {
				b.WriteString(strings.Repeat(" ", end-column))
			} else {
				b.WriteString(theme.Ink(run.String(), series[who].C, false))
			}
			column = end
		}
		out[row] = b.String()
	}
	return out
}

func clip(text string, width int) string {
	runes := []rune(text)
	if len(runes) > width && width > 0 {
		return string(runes[:width])
	}
	return text
}

func abs(value int) int {
	if value < 0 {
		return -value
	}
	return value
}
