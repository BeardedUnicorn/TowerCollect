package chart

import (
	"strings"
	"testing"

	"github.com/charmbracelet/x/ansi"

	"towercollect/dashboard/internal/proto"
)

func TestBucketIsTheMeanOfEachStretchAtItsFirstWave(t *testing.T) {
	var pts [][]float64
	for wave := 1; wave <= 10; wave++ {
		pts = append(pts, []float64{float64(wave), float64(wave * 10)})
	}
	got := Bucket(pts, 5)
	if len(got) != 5 || got[0][0] != 1 || got[0][1] != 15 || got[4][0] != 9 || got[4][1] != 95 {
		t.Fatalf("%v", got)
	}
	// A series no longer than the count is left as it is.
	if len(Bucket(pts, 10)) != 10 || len(Bucket(pts, 40)) != 10 {
		t.Fatal("a short series was squeezed")
	}
	if values := BucketValues([]float64{1, 3, 5, 7}, 2); values[0] != 2 || values[1] != 6 {
		t.Fatalf("%v", values)
	}
}

func TestLinesAreAsWideAndAsTallAsAsked(t *testing.T) {
	series := []proto.Series{
		{Name: "rising", C: "basic", Pts: [][]float64{{1, 0}, {50, 50}, {100, 100}}},
		{Name: "flat", C: "ranged", Pts: [][]float64{{1, 40}, {100, 40}}},
	}
	for _, y := range []string{"auto", "percent", "hidden"} {
		rows := Lines(series, 60, 9, y, true)
		if len(rows) != 9 {
			t.Fatalf("%s: %d rows", y, len(rows))
		}
		for index, row := range rows {
			if width := ansi.StringWidth(row); width != 60 {
				t.Errorf("%s: row %d is %d cells", y, index, width)
			}
		}
		text := ansi.Strip(strings.Join(rows, "\n"))
		if (y == "hidden") == strings.Contains(text, "100") {
			t.Errorf("%s: the axis's figures: %s", y, text)
		}
	}
	// The rising line starts at the foot on the left and ends at the top on the right.
	rows := Lines(series[:1], 60, 9, "percent", true)
	top, foot := []rune(ansi.Strip(rows[0])), []rune(ansi.Strip(rows[8]))
	if top[len(top)-1] == ' ' || top[8] != ' ' || foot[8] == ' ' || foot[len(foot)-1] != ' ' {
		t.Fatalf("%q\n%q", string(top), string(foot))
	}
}

func TestASparklineShowsTheNewestValuesAtItsWidth(t *testing.T) {
	values := make([]float64, 100)
	for index := range values {
		values[index] = float64(index)
	}
	spark := []rune(ansi.Strip(Sparkline(values, 10, "basic")))
	if len(spark) != 10 || spark[9] != '█' || spark[0] == '▁' {
		t.Fatalf("%q", string(spark))
	}
	if short := ansi.Strip(Sparkline([]float64{0, 1}, 6, "basic")); short != "▁█    " {
		t.Fatalf("%q", short)
	}
}

func TestAbbreviated(t *testing.T) {
	for value, want := range map[float64]string{0: "0", 188: "188", 98.6: "98.6", 1234: "1.23K", 45_600_000: "45.6M", 3.5: "3.50", -2500: "-2.50K"} {
		if got := Abbreviated(value); got != want {
			t.Errorf("%v is %q, not %q", value, got, want)
		}
	}
}

func TestAPointWithoutBothFiguresIsLeftOut(t *testing.T) {
	// A malformed frame: points with no value, or nothing at all.
	pts := [][]float64{{1, 10}, {2}, {}, {3, 30}, nil, {4, 40}}
	if got := Bucket(pts, 10); len(got) != 3 || got[1][0] != 3 || got[2][1] != 40 {
		t.Fatalf("%v", got)
	}
	if got := Bucket(pts, 2); len(got) != 2 || got[0][1] != 10 || got[1][0] != 3 || got[1][1] != 35 {
		t.Fatalf("%v", got)
	}
	if got := Bucket([][]float64{{1}, {}}, 1); len(got) != 0 {
		t.Fatalf("%v", got)
	}
	rows := Lines([]proto.Series{{Pts: pts}, {Pts: [][]float64{{5}}}}, 30, 4, "", true)
	if len(rows) != 4 {
		t.Fatalf("%d rows", len(rows))
	}
}

func TestAbbreviatedCarriesWhatRoundsUpToTheNextLetter(t *testing.T) {
	for value, want := range map[float64]string{999_999: "1.00M", 999_600: "1.00M", 999.6: "1.00K", 99.96: "100", 9.996: "10", 1_000_000: "1.00M"} {
		if got := Abbreviated(value); got != want {
			t.Errorf("%v is %q, not %q", value, got, want)
		}
	}
}

func TestAChartOfOneRowIsLabelledWithItsTop(t *testing.T) {
	series := []proto.Series{{Name: "rising", C: "basic", Pts: [][]float64{{1, 10}, {2, 500}, {3, 900}}}}
	rows := Lines(series, 40, 1, "auto", false)
	if len(rows) != 1 || !strings.Contains(ansi.Strip(rows[0]), "900") {
		t.Fatalf("%q", rows)
	}
}
