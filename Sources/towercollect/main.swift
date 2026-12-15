// towercollect
//
// Works the game in its window and records every wave: it pauses and sets up each battle, watches
// the battle screen (health, cash, gems), and at each new wave films the STATS list and
// screenshots WAVE INFO. What it reads goes to CSV and JSONL files. With --no-stats it clicks
// nothing and only reads the Wave Info panel you leave open.
//
// README.md, beside Package.swift, says how to run it; the pages under docs/ say what it writes
// and does, and ARCHITECTURE.md how the code is put together. The code is in the files beside this one, by subject. The option list is in Usage.swift
// (`usageText`): `--help` prints it, and a test holds it to every option the parser takes.


runMain()
