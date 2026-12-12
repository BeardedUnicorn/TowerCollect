// towercollect-dash draws TowerCollect's dashboard. The capture tool starts it with the
// terminal as its screen and a socket as file 3, tells it what to draw (internal/proto), and
// hears back the keys that are its to act on. The Mac agent (remote/agent) starts it the same
// way with --agent, passes it the frames of the capture it has, and adds its own log, the last
// panel.
//
//	towercollect-dash --fd 3           the live dashboard
//	towercollect-dash --fd 3 --agent   the same under the Mac agent
//	towercollect-dash --render 120x34  every view that standard input sends, drawn once as text
package main

import (
	"bufio"
	"encoding/json"
	"flag"
	"fmt"
	"io"
	"os"
	"sync"

	tea "charm.land/bubbletea/v2"
	"github.com/charmbracelet/x/ansi"
	"github.com/charmbracelet/x/term"

	"towercollect/dashboard/internal/proto"
	"towercollect/dashboard/internal/ui"
)

// lines calls each for every line of a reader, however long the line.
func lines(from io.Reader, each func([]byte)) {
	reader := bufio.NewReaderSize(from, 1<<20)
	for {
		line, err := reader.ReadBytes('\n')
		if len(line) > 1 {
			each(line)
		}
		if err != nil {
			return
		}
	}
}

func main() {
	fd := flag.Int("fd", 3, "the file the capture tool is on")
	render := flag.String("render", "", "draw what standard input sends once, as text, at a size such as 120x34")
	agent := flag.Bool("agent", false, "started by the Mac agent: its log is the last panel, and it is all there is with no capture")
	flag.Parse()
	if *render != "" {
		renderOnce(*render, *agent)
		return
	}

	link := os.NewFile(uintptr(*fd), "capture tool")
	if link == nil {
		fmt.Fprintln(os.Stderr, "towercollect-dash is started by towercollect or the Mac agent, which gives it a socket to talk on")
		os.Exit(2)
	}
	var writing sync.Mutex
	model := ui.NewModel(func(request proto.Request) {
		line, err := json.Marshal(request)
		if err != nil {
			return
		}
		writing.Lock()
		defer writing.Unlock()
		link.Write(append(line, '\n'))
	})
	model.S.Agent = *agent
	program := tea.NewProgram(model)
	go func() {
		lines(link, func(line []byte) {
			kind, message, _ := proto.Decode(line, false)
			switch {
			case kind == "bye":
				program.Send(ui.Bye{})
			case message != nil:
				program.Send(message)
			}
		})
		// The capture tool has gone: there is nothing left to draw.
		program.Send(ui.LinkClosed{})
	}()
	if _, err := program.Run(); err != nil {
		fmt.Fprintln(os.Stderr, "towercollect-dash:", err)
		os.Exit(1)
	}
}

// renderOnce reads frames from standard input and, at each {"type":"render"}, prints the
// dashboard as it stands: the view the newest view frame was of, at the size given.
func renderOnce(size string, agent bool) {
	var width, height int
	if _, err := fmt.Sscanf(size, "%dx%d", &width, &height); err != nil || width < 1 || height < 1 {
		fmt.Fprintln(os.Stderr, "--render needs a size such as 120x34")
		os.Exit(2)
	}
	state := ui.State{Views: map[int]proto.ViewFrame{}, Agent: agent}
	look := ui.NewUI(width, height)
	// Colours where the output is a terminal that wants them; the text alone anywhere else.
	plain := os.Getenv("NO_COLOR") != "" || !term.IsTerminal(os.Stdout.Fd())
	out := bufio.NewWriter(os.Stdout)
	defer out.Flush()
	lines(os.Stdin, func(line []byte) {
		kind, message, _ := proto.Decode(line, false)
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
			look.Chosen, look.Capture, look.InfoType, look.TrendSection, look.Pick = &view, message.Show.Capture, message.Show.InfoType, message.Show.TrendSection, message.Show.Pick
		case *proto.Detail:
			state.Detail = message
		case *proto.Log:
			state.AddLog(&look, message.Lines)
		case *proto.AgentState:
			state.SetAgentState(&look, *message)
		case *proto.AgentLog:
			state.AddAgentLog(message.Lines)
		}
		if kind == "render" {
			text := ui.Render(&state, &look)
			if plain {
				text = ansi.Strip(text)
			}
			fmt.Fprintln(out, text)
			fmt.Fprintln(out)
		}
	})
}
