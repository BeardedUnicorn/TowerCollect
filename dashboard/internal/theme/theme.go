// Package theme is the dashboard's colours. The capture tool names a colour ("good", "basic");
// what the name looks like is decided here.
package theme

import (
	"image/color"

	"charm.land/lipgloss/v2"
)

var hexes = map[string]string{
	"basic":     "#FF5F5F",
	"fast":      "#FFD75F",
	"tank":      "#FF8700",
	"ranged":    "#5FD7D7",
	"boss":      "#D787D7",
	"protector": "#87D787",
	"text":      "#D7DCE2",
	"muted":     "#8A93A0",
	"rule":      "#4E5866",
	"accent":    "#5FAFFF",
	"good":      "#5FD787",
	// What needs attention has colours of its own: these two were once Fast's and Basic's,
	// and a row of Basic read as a row of errors.
	"warn":  "#FFFF87",
	"bad":   "#FF3355",
	"elite": "#AF87FF",
	"fleet": "#D7AF87",
	// The bar under the header's title and the chosen tab.
	"ink":   "#0B1220",
	"panel": "#1B2330",
}

// Color is a named colour; a name it does not know is the ordinary text colour.
func Color(name string) color.Color {
	if hex, ok := hexes[name]; ok {
		return lipgloss.Color(hex)
	}
	return lipgloss.Color(hexes["text"])
}

// Style is text in a named colour.
func Style(name string) lipgloss.Style {
	return lipgloss.NewStyle().Foreground(Color(name))
}

// Ink renders text in a named colour, bold or not. An empty name is the text colour.
func Ink(text, name string, bold bool) string {
	if text == "" {
		return ""
	}
	if name == "" {
		name = "text"
	}
	return Style(name).Bold(bold).Render(text)
}
