#!/bin/sh
# Holds tools/version.sh to what it says, in a repository made for it and thrown away.
#
#   tools/version-test.sh
set -eu
here="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
work="$(mktemp -d "${TMPDIR:-/tmp}/version.XXXXXX")"
trap 'rm -rf "$work"' EXIT

failed=0
check() { # name, expected, got
    if [ "$2" = "$3" ]; then echo "ok    $1"; else echo "FAIL  $1"; echo "  expected: $2"; echo "  got:      $3"; failed=1; fi
}
# (Nobody's own git settings: one that signs commits or tags would ask for a key.)
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@localhost GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@localhost
repo="$work/repo"
mkdir -p "$repo/tools"
cp "$here/tools/version.sh" "$repo/tools/version.sh"
version() { "$repo/tools/version.sh" "$@"; }
commit() { echo "$1" > "$repo/file"; git -C "$repo" add -A; git -C "$repo" commit -qm "$1"; }

check "with no git the version is 0.0.0" 0.0.0 "$(version)"
check "with no git the commit is empty" "" "$(version --commit)"
check "with no git the code is empty" "" "$(version --code)"

git -C "$repo" init -q
check "with no commit yet the version is 0.0.0" 0.0.0 "$(version)"
check "with no commit yet the code is empty" "" "$(version --code)"
commit one
check "with no tag the version is 0.0.0" 0.0.0 "$(version)"
git -C "$repo" tag v0.2.0
check "on a tag the version is the tag's" 0.2.0 "$(version)"
check "the commit has no tag in it" "$(git -C "$repo" rev-parse --short HEAD)" "$(version --commit)"
commit two
commit three
check "each commit since the tag raises the last figure" 0.2.2 "$(version)"
check "the code is 2000 and every commit" 2003 "$(version --code)"
git -C "$repo" tag v0.3.0-beta
git -C "$repo" tag vnext
check "a tag that is not a plain release is passed over" 0.2.2 "$(version)"
echo changed > "$repo/file"
check "a change not committed is said beside the commit" "$(git -C "$repo" rev-parse --short HEAD)-dirty" "$(version --commit)"
check "a change not committed leaves the version" 0.2.2 "$(version)"
commit four
git -C "$repo" tag -a v0.3.4 -m 'a tag with a message'
commit five
check "a tag with a message counts, from its own last figure" 0.3.5 "$(version)"
check "the commit has no tag in it though the tag has a message" "$(git -C "$repo" rev-parse --short HEAD)" "$(version --commit)"
version --stamp "$work/tool"
check "a tool just built is stamped with both" "0.3.5 $(git -C "$repo" rev-parse --short HEAD)" "$(cat "$work/tool.version")"
git -C "$repo" worktree add -q "$work/tree"
check "a worktree says the same" 0.3.5 "$("$work/tree/tools/version.sh")"
git clone -q --depth 1 "file://$repo" "$work/shallow"
check "a checkout without its history has no code" "" "$("$work/shallow/tools/version.sh" --code)"
mkdir -p "$repo/inside/tools"
cp "$here/tools/version.sh" "$repo/inside/tools/"
check "a copy inside another repository does not take its tags" 0.0.0 "$("$repo/inside/tools/version.sh")"
set +e
version --other > /dev/null 2>&1
status=$?
set -e
check "an option it does not know is refused" 2 "$status"

exit "$failed"
