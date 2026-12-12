// Package proto is what the capture tool and the dashboard say to each other: one JSON
// object to a line, both ways. The capture tool's copy of these shapes is
// Sources/towercollect/DashboardProtocol.swift; Version goes up when a field changes its
// meaning.
package proto

// Version is the protocol version this dashboard speaks. 2: u sends "resume", and p only pauses.
// 3: the run strip, a picked row, the battle and run keys, and Hello said again for another run.
const Version = 3

// Span is a piece of text, the name of its colour and whether it is bold.
type Span struct {
	T string `json:"t"`
	C string `json:"c,omitempty"`
	B bool   `json:"b,omitempty"`
}

type Column struct {
	Title string `json:"title"`
	W     int    `json:"w"`
	Right bool   `json:"right"`
	C     string `json:"c,omitempty"`
	// Min is the panel width under which the column is left out.
	Min int `json:"min,omitempty"`
}

type Row struct {
	Cells []Span `json:"cells"`
	Tail  []Span `json:"tail,omitempty"`
}

// Table is shown with as many rows as there is room for: the first of them ("head") or the
// last ("tail").
type Table struct {
	Cols      []Column `json:"cols"`
	Rows      []Row    `json:"rows"`
	Keep      string   `json:"keep"`
	TailTitle string   `json:"tailTitle,omitempty"`
	Empty     string   `json:"empty,omitempty"`
	// Focus is the row that must stay in sight (the picked one) where the rows are too many.
	Focus *int `json:"focus,omitempty"`
}

type Series struct {
	Name string      `json:"name"`
	C    string      `json:"c"`
	Pts  [][]float64 `json:"pts"`
}

type Bar struct {
	Name string  `json:"name"`
	C    string  `json:"c"`
	Cur  float64 `json:"cur"`
	Base float64 `json:"base"`
}

type StripRow struct {
	Label  string `json:"label"`
	States []int  `json:"states"`
}

type SectionRow struct {
	Label string `json:"label"`
	Value string `json:"value"`
	Odd   bool   `json:"odd,omitempty"`
}

type Section struct {
	Name string       `json:"name"`
	Rows []SectionRow `json:"rows"`
}

// Block is one piece of a view, drawn under the one before it. K says which: "text",
// "chart", "table", "bars", "strip", "sections" or "row".
type Block struct {
	K        string     `json:"k"`
	Spans    []Span     `json:"spans,omitempty"`
	Title    string     `json:"title,omitempty"`
	Series   []Series   `json:"series,omitempty"`
	From     int        `json:"from,omitempty"`
	To       int        `json:"to,omitempty"`
	Y        string     `json:"y,omitempty"`
	Zero     bool       `json:"zero,omitempty"`
	Table    *Table     `json:"table,omitempty"`
	Bars     []Bar      `json:"bars,omitempty"`
	Note     string     `json:"note,omitempty"`
	Strip    []StripRow `json:"strip,omitempty"`
	Sections []Section  `json:"sections,omitempty"`
	Wave     *int       `json:"wave,omitempty"`
	Pass     int        `json:"pass,omitempty"`
	Children []Block    `json:"children,omitempty"`
	First    int        `json:"first,omitempty"`
	MinRest  int        `json:"minRest,omitempty"`
	// X is what a chart's From and To count ("battle"); none is "wave".
	X string `json:"x,omitempty"`
}

type ViewName struct {
	ID    int    `json:"id"`
	Long  string `json:"long"`
	Mid   string `json:"mid"`
	Short string `json:"short"`
	Inner int    `json:"inner"`
	// Steps is what the , and . keys step through in the view: "page", "type", "section", or
	// "pick" (a row of its table, which Enter opens).
	Steps string `json:"steps,omitempty"`
	// InnerNames names the view's own graphs, where it has several.
	InnerNames []string `json:"innerNames,omitempty"`
}

type GroupName struct {
	Long  string     `json:"long"`
	Short string     `json:"short"`
	Views []ViewName `json:"views"`
}

type Hello struct {
	Type         string      `json:"type"`
	V            int         `json:"v"`
	Folder       string      `json:"folder"`
	Replaying    bool        `json:"replaying"`
	Motion       bool        `json:"motion"`
	LogLimit     int         `json:"logLimit"`
	Groups       []GroupName `json:"groups"`
	CaptureNames []string    `json:"captureNames"`
}

type Footer struct {
	Head     string `json:"head"`
	Count    Span   `json:"count"`
	Readers  string `json:"readers"`
	Learned  *Span  `json:"learned,omitempty"`
	Disputed string `json:"disputed,omitempty"`
	Waiting  string `json:"waiting,omitempty"`
	Gems     string `json:"gems,omitempty"`
}

type Status struct {
	Type        string   `json:"type"`
	Title       string   `json:"title"`
	Mark        string   `json:"mark"`
	Word        string   `json:"word"`
	Tone        string   `json:"tone"`
	Facts       []string `json:"facts"`
	Folder      string   `json:"folder"`
	State       string   `json:"state"`
	Quiet       int      `json:"quiet"`
	HasWaves    bool     `json:"hasWaves"`
	HasStats    bool     `json:"hasStats"`
	DefaultView int      `json:"defaultView"`
	Wave        *int     `json:"wave,omitempty"`
	Incomplete  int      `json:"incomplete"`
	Learned     int      `json:"learned"`
	Footer      Footer   `json:"footer"`
	// Scope names the run and battle everything sent is of. When it changes, what was sent
	// before is of something else.
	Scope string `json:"scope"`
	// Runs is every run there is, oldest first, for the strip at the top.
	Runs []RunTab `json:"runs"`
}

// RunTab is one run in the strip at the top: the one being shown, and the one being captured.
type RunTab struct {
	Name  string `json:"name"`
	Shown bool   `json:"shown"`
	Live  bool   `json:"live"`
}

type Chance struct {
	Name string `json:"name"`
	Text string `json:"text"`
	Lit  bool   `json:"lit"`
	Zero bool   `json:"zero"`
}

type FactLine struct {
	Label string `json:"label"`
	Facts []Span `json:"facts"`
}

type ThisWave struct {
	Chances  []Chance   `json:"chances"`
	Elites   string     `json:"elites"`
	Fleets   string     `json:"fleets"`
	Boss     bool       `json:"boss"`
	Speed    string     `json:"speed"`
	SpeedLit bool       `json:"speedLit"`
	Rate     string     `json:"rate"`
	RateLit  bool       `json:"rateLit"`
	Skips    string     `json:"skips"`
	Active   string     `json:"active,omitempty"`
	Lines    []FactLine `json:"lines"`
}

type TotalRow struct {
	Name  string    `json:"name"`
	Count string    `json:"count"`
	Share string    `json:"share"`
	Gain  string    `json:"gain"`
	Spark []float64 `json:"spark"`
}

type Totals struct {
	Note   string     `json:"note"`
	None   bool       `json:"none"`
	Total  string     `json:"total"`
	Gain   string     `json:"gain"`
	Ratio  string     `json:"ratio"`
	Rows   []TotalRow `json:"rows"`
	Others string     `json:"others"`
	Report string     `json:"report,omitempty"`
}

type Event struct {
	Wave *int   `json:"wave,omitempty"`
	Text string `json:"text"`
	Kind string `json:"kind"`
}

type Panels struct {
	Type      string   `json:"type"`
	ModeNote  string   `json:"modeNote"`
	Notes     []string `json:"notes"`
	ThisWave  ThisWave `json:"thisWave"`
	Totals    Totals   `json:"totals"`
	Events    []Event  `json:"events"`
	LastWaves Table    `json:"lastWaves"`
}

// Show is what the dashboard asks to be shown. The capture tool answers with the same
// numbers, put right where they were out of range.
type Show struct {
	View         int `json:"view"`
	Capture      int `json:"capture"`
	InfoType     int `json:"infoType"`
	TrendSection int `json:"trendSection"`
	Detail       int `json:"detail"`
	// Pick is the row picked in a view whose Steps is "pick".
	Pick int `json:"pick"`
	Seq  int `json:"seq"`
}

type ViewFrame struct {
	Type   string  `json:"type"`
	Show   Show    `json:"show"`
	Blocks []Block `json:"blocks"`
}

type Detail struct {
	Type  string `json:"type"`
	Back  int    `json:"back"`
	Head  []Span `json:"head"`
	Table Table  `json:"table"`
}

type LogLine struct {
	ID   int    `json:"id"`
	Kind string `json:"kind"`
	Text string `json:"text"`
}

type Log struct {
	Type  string    `json:"type"`
	Lines []LogLine `json:"lines"`
}

// AgentLine is a line of the Mac agent's own log (remote/agent): when it was said ("19:42:43"),
// what part of the agent it is about ("command", "tool", "database"…), whether it is about
// something that went wrong, and what happened.
type AgentLine struct {
	At   string `json:"at"`
	Area string `json:"area"`
	Warn bool   `json:"warn,omitempty"`
	Text string `json:"text"`
}

// AgentLog is lines of the agent's log. The Mac agent alone sends it, to a dashboard it started
// with --agent; the capture tool never does.
type AgentLog struct {
	Type  string      `json:"type"`
	Lines []AgentLine `json:"lines"`
}

// AgentState is how the Mac agent stands, from the agent alone. Tool is whether a capture's
// frames are being sent: with none, what the tool sent before is let go, and the header is
// drawn from the rest. LogFile is where the agent keeps its log.
type AgentState struct {
	Type    string   `json:"type"`
	Tool    bool     `json:"tool"`
	Title   string   `json:"title"`
	Mark    string   `json:"mark"`
	Word    string   `json:"word"`
	Tone    string   `json:"tone"`
	Facts   []string `json:"facts"`
	LogFile string   `json:"logFile,omitempty"`
}

// Request is a line from the dashboard to the capture tool.
type Request struct {
	Type string `json:"type"`
	V    int    `json:"v,omitempty"`
	W    int    `json:"w,omitempty"`
	H    int    `json:"h,omitempty"`
	Name string `json:"name,omitempty"`
	Show *Show  `json:"show,omitempty"`
}
