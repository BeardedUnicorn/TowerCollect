#!/usr/bin/env python3
"""Gives a run's rows the STATS counts they were written without.

A row of readings.jsonl is written when its wave's wait runs out, with or without the wave's
count; until schema 3 a count that came later was dropped, though stats.csv has it. This joins
stats.csv back to those rows, by battle and wave, and writes the result to another file: the
run's own files are only read.

    tools/join-late-stats.py out/<run> [readings.joined.jsonl]

What comes back: `stats` and `statsCapturedAt`, with "statsJoined": true on each such row. Not
`statsMore` (stats.csv does not have it), and not a count stats.csv marks incomplete.
"""
import csv, json, sys

def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    folder = sys.argv[1].rstrip("/")
    out_path = sys.argv[2] if len(sys.argv) > 2 else f"{folder}/readings.joined.jsonl"

    # stats.csv by (battle, tier, wave): a wave lower than the last is a new battle's.
    counts, battle, last = {}, 1, None
    with open(f"{folder}/stats.csv", newline="") as handle:
        reader = csv.reader(handle)
        header = next(reader)
        names = header[5:-1] if header[-1] == "battle" else header[5:]
        for line in reader:
            if len(line) < 5 or not line[3]:
                continue
            wave = int(line[3])
            if last is not None and wave < last:
                battle += 1
            last = wave
            if line[4] != "yes":
                continue
            counts[(battle, int(line[2]), wave)] = (line[1], dict(zip(names, line[5:5 + len(names)])))

    # The JSON rows name the counts as the game does ("Total Enemies"); the CSV drops the spaces.
    spelled = {}
    joined = without = 0
    rows = []
    with open(f"{folder}/readings.jsonl") as handle:
        for text in handle:
            if not text.strip():
                continue
            row = json.loads(text)
            rows.append(row)
            for name in row.get("stats", {}):
                spelled[name.replace(" ", "")] = name
    battle, last = 1, None
    with open(out_path, "w") as out:
        for row in rows:
            wave = row.get("panelWave")
            if wave is not None and "kind" not in row:
                if "battle" in row:
                    battle = row["battle"]
                elif last is not None and wave < last:
                    battle += 1
                last = wave
                if "stats" not in row:
                    found = counts.get((battle, row.get("tier"), wave))
                    if found:
                        file, values = found
                        row["stats"] = {spelled.get(name, name): value for name, value in values.items()}
                        row["statsAt"] = "end"
                        row["statsJoined"] = True
                        if file.endswith("-stats.png"):
                            row["statsCapturedAt"] = file[:-len("-stats.png")]
                        joined += 1
                    else:
                        without += 1
            out.write(json.dumps(row, sort_keys=True, separators=(",", ":"), ensure_ascii=False) + "\n")
    print(f"{len(rows)} lines read; {joined} rows given their count from stats.csv; {without} still without one. Written to {out_path}")

if __name__ == "__main__":
    main()
