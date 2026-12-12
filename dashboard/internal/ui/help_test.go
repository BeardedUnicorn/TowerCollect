package ui

import (
	"strings"
	"testing"

	"github.com/charmbracelet/x/ansi"
)

// The keys list takes the rows of the panels under the view too, while it is shown, so its last
// lines are not cut off: the run's own keys and "these keys" are all there.
func TestTheKeysAreAllShown(t *testing.T) {
	done := false
	fixture(t, 120, 40, func(s *State, u *UI) {
		if done {
			return
		}
		done = true
		u.ShowHelp = true
		lines := strings.Split(ansi.Strip(Render(s, u)), "\n")
		if len(lines) != u.H {
			t.Fatalf("%d rows", len(lines))
		}
		text := strings.Join(lines, "\n")
		for _, said := range []string{"these keys", "capture.log", "Any key closes this"} {
			if !strings.Contains(text, said) {
				t.Fatalf("%q is not shown:\n%s", said, text)
			}
		}
	})
}
