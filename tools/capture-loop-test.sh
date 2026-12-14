#!/bin/sh
# Holds ./capture's restart loop to what it says: a recognition outage (status 75) is waited out
# however many times it comes, with the start after it reading on the CPU, and three crashes in
# ten minutes end it. The tool is a stand-in that only notes how it was started, so nothing is
# built and the game is not touched.
#
#   tools/capture-loop-test.sh
set -eu
here="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
work="$(mktemp -d "${TMPDIR:-/tmp}/capture-loop.XXXXXX")"
trap 'rm -rf "$work"' EXIT

# The stand-in: a line for each start (how many starts before it, why, whether on the CPU), then
# the status the line of $work/plan for this start names ("75", "crash", or "0").
cat > "$work/tool" <<'TOOL'
#!/bin/sh
echo "${TOWER_CAPTURE_RELAUNCH:-} ${TOWER_CAPTURE_RELAUNCH_REASON:-} ${TOWER_RECOGNISER_CPU:-0}" >> "$CAPTURE_TEST/starts"
nth=$(wc -l < "$CAPTURE_TEST/starts" | tr -d ' ')
how=$(sed -n "${nth}p" "$CAPTURE_TEST/plan")
case "$how" in
    crash) kill -SEGV $$ ;;
    *) exit "${how:-0}" ;;
esac
TOOL
chmod +x "$work/tool"

failed=0
check() { # name, expected, got
    if [ "$2" = "$3" ]; then echo "ok    $1"; else echo "FAIL  $1"; echo "  expected: $2"; echo "  got:      $3"; failed=1; fi
}
run() { # the plan's lines → the script's status; its messages go to $work/said
    : > "$work/starts"
    printf '%s\n' "$@" > "$work/plan"
    set +e
    CAPTURE_TEST="$work" TOWER_CAPTURE_TOOL="$work/tool" TOWER_CAPTURE_WAITS="0 0 0 0" "$here/capture" < /dev/null > /dev/null 2> "$work/said"
    status=$?
    set -e
}

# Five outages one after another, then a run that ends by itself: every one is waited out.
run 75 75 75 75 75 0
check "an outage is waited out however often it comes: the status" 0 "$status"
check "an outage is waited out: the starts" "0 crash 0|1 recognition 1|2 recognition 1|3 recognition 1|4 recognition 1|5 recognition 1" "$(paste -sd'|' - < "$work/starts")"
check "each outage is counted in what is said" 5 "$(grep -c 'text recognition stopped working (outage' "$work/said")"

# Three crashes in ten minutes: the third ends it, with the crash's status (128 + 11).
run crash crash crash 0
check "three crashes end it: the status" 139 "$status"
check "three crashes end it: the starts" "0 crash 0|1 crash 0|2 crash 0" "$(paste -sd'|' - < "$work/starts")"

# A crash after an outage is started on the recogniser it would have had: not on the CPU.
run 75 crash 0
check "the CPU is for the start after an outage alone" "0 crash 0|1 recognition 1|2 crash 0" "$(paste -sd'|' - < "$work/starts")"

# Outages do not count towards the three crashes.
run 75 75 crash crash 0
check "outages are not crashes: the status" 0 "$status"

# The agent, starting a capture in place of one that stopped answering, says so: the tool's first
# start is then a start again, with its reason, and not on the CPU (that is for an outage).
: > "$work/starts"
printf '%s\n' 0 > "$work/plan"
CAPTURE_TEST="$work" TOWER_CAPTURE_TOOL="$work/tool" TOWER_CAPTURE_STARTS=2 TOWER_CAPTURE_REASON=stalled "$here/capture" < /dev/null > /dev/null 2> "$work/said" || true
check "a start in place of a capture that stopped answering is a start again" "2 stalled 0" "$(paste -sd'|' - < "$work/starts")"

# An error the tool reports itself ends the run with its status, and is not started again.
run 3 0
check "an error of the tool's own ends the run" "3 1" "$status $(wc -l < "$work/starts" | tr -d ' ')"

exit $failed
