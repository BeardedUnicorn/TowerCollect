#!/bin/sh
# Every check there is, one after another: the agent's types and tests, the app's types and tests,
# the push function's tests, the version worked out from git, ./capture's restart loop, and the Swift
# tool's tests. It stops at the first that fails. `pnpm check` runs it; .github/workflows/check.yml runs the same on GitHub, but
# for the Swift tests where GitHub's Mac has a Swift older than 6.4: it skips them and still passes.
#
#   tools/check.sh              everything
#   tools/check.sh --no-swift   all but the Swift tests (a build at full speed has stalled a live
#                               capture's text recognition: run them here when it has ended)
#
# The database rules' tests are passed over unless the database's emulator is running
# (firebase emulators:start --only auth,database, in remote/firebase).
set -eu
here="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
cd "$here"
swift=1
[ "${1:-}" != "--no-swift" ] || swift=0
step() { printf '\n== %s\n' "$1"; }

step "the agent: types"
pnpm --silent --filter @towercollect/agent typecheck
step "the agent: tests"
pnpm --silent --filter @towercollect/agent test
step "the app: types"
pnpm --silent --filter @towercollect/app exec tsc --noEmit
step "the app: tests"
pnpm --silent --filter @towercollect/app test
if [ -d remote/firebase/functions/node_modules ]; then
    step "the push function: tests"
    (cd remote/firebase/functions && node --test)
else
    step "the push function: passed over (npm install in remote/firebase/functions first)"
fi
step "the version worked out from git"
tools/version-test.sh
step "./capture: the restart loop"
tools/capture-loop-test.sh
if [ "$swift" = 1 ]; then
    step "the tool: tests"
    # While a capture runs, the build gives way to it.
    if pgrep -x towercollect >/dev/null 2>&1; then taskpolicy -b swift test; else swift test; fi
else
    step "the tool: passed over (--no-swift)"
fi
printf '\nEvery check passed.\n'
