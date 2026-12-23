#!/bin/sh
# Which version this checkout is: one number for the Mac app, the Android app, the agent and the
# capture tool, worked out from git, so that nobody types one into a file (since 2026-12-23; 0.2.0
# was typed into six).
#
#   tools/version.sh            0.2.7: the last release's tag (v0.2.0), its last figure raised by
#                               the commits made since
#   tools/version.sh --commit   a5ced3c, or a5ced3c-dirty with changes not committed
#   tools/version.sh --code     2504: Android's versionCode, 2000 and every commit there is
#   tools/version.sh --stamp T  writes "0.2.7 a5ced3c" to T.version, beside the tool T just built.
#                               Whoever builds the tool calls it (./capture, the agent's machine.ts),
#                               and the tool says what is there: the checkout may have gone on since
#
# A release is a tag, vX.Y.Z, higher than what this says already. With no git, or no such tag (GitHub
# checks out one commit and no tags), the version is 0.0.0 and the commit or the code is empty where
# it is not known: a build goes on without them.
set -u
here="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
# (Only this checkout's own .git: a copy without one, unpacked inside another repository, is not to
# take that one's tags for its own. In a worktree .git is a file.)
git() { [ -e "$here/.git" ] && command git -C "$here" "$@" 2>/dev/null; }

case "${1:-}" in
    '')
        # Only a plain vX.Y.Z is a release: v0.3.0-beta is passed over. (--match is a glob, which
        # cannot say "figures alone", so what it lets by is looked at again.)
        said="$(git describe --tags --long --match 'v[0-9]*.[0-9]*.[0-9]*' --exclude '*[!v0-9.]*')"
        parts="$(printf '%s\n' "$said" | sed -nE 's/^v([0-9]+)\.([0-9]+)\.([0-9]+)-([0-9]+)-g[0-9a-f]+$/\1 \2 \3 \4/p')"
        [ -n "$parts" ] || parts='0 0 0 0'
        # shellcheck disable=SC2086
        set -- $parts
        echo "$1.$2.$(($3 + $4))" ;;
    --commit)
        # (No tag in it, whatever tags there are: the version says that.)
        git describe --always --dirty --exclude '*' || true ;;
    --code)
        # Not worked out from the version, as Tauri would (0.2.7 is 2007 there): a thousand commits
        # after 0.2.0 would be 0.3.0's, and Android puts no lower code over a higher one. 2000 is what
        # 0.2.0 went out with. A checkout without its history cannot count it.
        if [ "$(git rev-parse --is-shallow-repository)" = false ] && count="$(git rev-list --count HEAD)"; then echo $((2000 + count)); fi ;;
    --stamp)
        # (Whole or not at all: a tool may be starting.)
        echo "$("$0") $("$0" --commit)" > "$2.version.$$" && mv -f "$2.version.$$" "$2.version" ;;
    *)
        echo "tools/version.sh: $1 is not known (--commit, --code, --stamp, or nothing)" >&2
        exit 2 ;;
esac
