package ui

import (
	"strings"
	"testing"

	tea "charm.land/bubbletea/v2"

	"towercollect/dashboard/internal/proto"
)

// told is a dashboard that has had the fixture's frames and a terminal's size, and what it
// has said back.
func told(t *testing.T) (*Model, *[]proto.Request) {
	t.Helper()
	var said []proto.Request
	model := NewModel(func(request proto.Request) { said = append(said, request) })
	model.Update(tea.WindowSizeMsg{Width: 150, Height: 44})
	first := true
	fixture(t, 150, 44, func(s *State, u *UI) {
		if first {
			first = false
			hello, status, panels := s.Hello, s.Status, s.Panels
			model.Update(&hello)
			model.Update(&status)
			model.Update(&panels)
		}
		frame := s.Views[u.View(s)]
		if frame.Show.Capture == 0 {
			model.S.Views[frame.Show.View] = frame
		}
	})
	return model, &said
}

func press(model *Model, keys ...string) {
	for _, key := range keys {
		model.key(key)
		model.ask()
	}
}

func TestItSaysItIsReadyAndAsksForTheViewItShows(t *testing.T) {
	model, said := told(t)
	if len(*said) < 2 || (*said)[0].Type != "ready" || (*said)[0].V != proto.Version || (*said)[0].W != 150 {
		t.Fatalf("%+v", *said)
	}
	last := (*said)[len(*said)-1]
	if last.Type != "show" || last.Show.View != 0 || last.Show.Detail != -1 || last.Show.Seq != 1 {
		t.Fatalf("%+v %+v", last, last.Show)
	}
	// Nothing has changed: nothing more is asked.
	before := len(*said)
	model.ask()
	if len(*said) != before {
		t.Fatal("it asked again for what it has")
	}
}

func TestAGroupsKeyShowsItsFirstViewAndThenItsNext(t *testing.T) {
	model, said := told(t)
	press(model, "2")
	if model.U.View(&model.S) != 5 {
		t.Fatalf("view %d", model.U.View(&model.S))
	}
	press(model, "2", "2", "2", "2")
	if model.U.View(&model.S) != 5 {
		t.Fatalf("four more presses of a group of four leave view %d", model.U.View(&model.S))
	}
	// Cards and Perks is the group after Battle: its key shows the cards, and pressed again the perks.
	press(model, "5")
	if model.U.View(&model.S) != 19 {
		t.Fatalf("view %d", model.U.View(&model.S))
	}
	press(model, "5")
	if model.U.View(&model.S) != 20 {
		t.Fatalf("view %d", model.U.View(&model.S))
	}
	press(model, "6")
	if model.U.View(&model.S) != 15 || model.U.Capture != 0 {
		t.Fatalf("view %d/%d", model.U.View(&model.S), model.U.Capture)
	}
	// The Capture group has one view with graphs of its own: its key goes through them.
	press(model, "6", "6")
	if model.U.Capture != 2 {
		t.Fatalf("graph %d", model.U.Capture)
	}
	last := (*said)[len(*said)-1]
	if last.Type != "show" || last.Show.View != 15 || last.Show.Capture != 2 {
		t.Fatalf("%+v", last.Show)
	}
}

func TestTheArrowsGoThroughEveryViewAndTheCapturesGraphs(t *testing.T) {
	model, _ := told(t)
	press(model, "left")
	// The last view is the list of every run; before it, the run's battle by battle, which
	// has four graphs of its own.
	if model.U.View(&model.S) != 18 {
		t.Fatalf("left of the first view is %d/%d", model.U.View(&model.S), model.U.Capture)
	}
	press(model, "left")
	if model.U.View(&model.S) != 17 || model.U.Capture != 3 {
		t.Fatalf("%d/%d", model.U.View(&model.S), model.U.Capture)
	}
	press(model, "left")
	if model.U.View(&model.S) != 17 || model.U.Capture != 2 {
		t.Fatalf("%d/%d", model.U.View(&model.S), model.U.Capture)
	}
	press(model, "right", "right", "right")
	if model.U.View(&model.S) != 0 {
		t.Fatalf("view %d", model.U.View(&model.S))
	}
	press(model, "tab")
	if model.U.View(&model.S) != 1 {
		t.Fatalf("view %d", model.U.View(&model.S))
	}
}

func TestTheKeysThatAreTheCaptureToolsAreSentToIt(t *testing.T) {
	model, said := told(t)
	*said = nil
	press(model, "p", "u", "space", "e", "q")
	names := []string{}
	for _, request := range *said {
		if request.Type == "cmd" {
			names = append(names, request.Name)
		}
	}
	if len(names) != 5 || names[0] != "pause" || names[1] != "resume" || names[2] != "replayPause" || names[3] != "replayEnd" || names[4] != "stop" {
		t.Fatalf("%v", names)
	}
	// Any key puts the help away, and q still stops.
	*said = nil
	press(model, "?")
	if !model.U.ShowHelp {
		t.Fatal("no help")
	}
	press(model, "q")
	if model.U.ShowHelp || len(*said) != 1 || (*said)[0].Name != "stop" {
		t.Fatalf("%v %+v", model.U.ShowHelp, *said)
	}
}

func TestCommaAndFullStopStepThroughWhatTheViewHas(t *testing.T) {
	model, said := told(t)
	// Values by type: another enemy. The capture tool says what the number came to.
	press(model, "2", "2", "2", ",")
	if model.U.View(&model.S) != 7 || model.U.InfoType != -1 {
		t.Fatalf("view %d type %d", model.U.View(&model.S), model.U.InfoType)
	}
	last := (*said)[len(*said)-1]
	model.Update(&proto.ViewFrame{Show: proto.Show{View: 7, InfoType: 11, Detail: -1, Seq: last.Show.Seq}})
	if model.U.InfoType != 11 {
		t.Fatalf("type %d", model.U.InfoType)
	}
	before := len(*said)
	model.ask()
	if len(*said) != before {
		t.Fatal("it asked again after being answered")
	}
	// An answer to an older asking does not undo a newer key.
	press(model, ".", ".")
	model.Update(&proto.ViewFrame{Show: proto.Show{View: 7, InfoType: 0, Detail: -1, Seq: last.Show.Seq}})
	if model.U.InfoType != 13 {
		t.Fatalf("type %d", model.U.InfoType)
	}
	// A wave's table: d opens it on the newest wave, the comma steps back, Esc closes.
	press(model, "d", ",", ",")
	if model.U.Detail != 2 {
		t.Fatalf("detail %d", model.U.Detail)
	}
	press(model, "esc")
	if model.U.Detail != -1 {
		t.Fatalf("detail %d", model.U.Detail)
	}
	// Battle stats: its pages, and no further than it has.
	press(model, "4")
	pages := SectionPageCount(&model.S, &model.U)
	press(model, ".", ".", ".", ".", ".")
	if pages < 1 || model.U.SweepPage != pages-1 {
		t.Fatalf("page %d of %d", model.U.SweepPage, pages)
	}
}

func TestTheLogKeyGoesThroughItsFilters(t *testing.T) {
	model, _ := told(t)
	press(model, "l")
	if model.U.LogFilter != LogReaders || !model.U.LogFilterChosen {
		t.Fatalf("%+v", model.U)
	}
	press(model, "l")
	if model.U.LogFilter != LogOff {
		t.Fatalf("%+v", model.U)
	}
	if Compute(150, 44, true, model.U.LogFilter, true).LogOn {
		t.Fatal("the log is drawn when it is off")
	}
	press(model, "l")
	if model.U.LogFilter != LogAll {
		t.Fatalf("%+v", model.U)
	}
}

func TestTheBattleAndRunKeysAreSentToTheCaptureTool(t *testing.T) {
	model, said := told(t)
	*said = nil
	press(model, "[", "]", "{", "}", "r")
	names := []string{}
	for _, request := range *said {
		if request.Type == "cmd" {
			names = append(names, request.Name)
		}
	}
	if strings.Join(names, " ") != "battleBefore battleAfter runBefore runAfter home" {
		t.Fatalf("%v", names)
	}
	// Enter opens a row only in a view that has rows to pick from.
	*said = nil
	press(model, "enter")
	if len(*said) != 0 {
		t.Fatalf("Enter said %+v in a view with nothing to pick", *said)
	}
	model.S.Hello.Groups[0].Views[0].Steps = "pick"
	press(model, ".", ".", "enter")
	last := (*said)[len(*said)-1]
	if last.Type != "cmd" || last.Name != "open" || last.Show == nil || last.Show.Pick != 2 {
		t.Fatalf("%+v", last)
	}
	// The capture tool says what the row picked came to.
	asked := (*said)[len(*said)-2]
	model.Update(&proto.ViewFrame{Show: proto.Show{View: 0, Pick: 1, Detail: -1, Seq: asked.Show.Seq}})
	if model.U.Pick != 1 {
		t.Fatalf("pick %d", model.U.Pick)
	}
}

func TestAnotherRunOrBattleLetsGoOfWhatWasDrawn(t *testing.T) {
	model, _ := told(t)
	model.Update(&proto.Log{Lines: []proto.LogLine{{ID: 1, Kind: "note", Text: "a line of the run's log"}}})
	if len(model.S.Views) == 0 || len(model.S.Log) == 0 {
		t.Fatal("the fixture left nothing to let go of")
	}
	// Another battle of the same run: its frames are not the ones kept. The log is the run's.
	status := model.S.Status
	status.Scope = "#1"
	model.Update(&status)
	if len(model.S.Views) != 0 || len(model.S.Log) == 0 {
		t.Fatalf("%d views, %d lines", len(model.S.Views), len(model.S.Log))
	}
	// Another run says hello again: nothing of the last one stays.
	hello := model.S.Hello
	hello.Folder = "out/another"
	model.Update(&hello)
	if len(model.S.Log) != 0 || model.S.Hello.Folder != "out/another" {
		t.Fatalf("%d lines", len(model.S.Log))
	}
}
