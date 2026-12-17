#!/usr/bin/env bash
# Brings malkkav/FlareUI's main into this fork's three branches, as CLAUDE.md describes, without pushing:
#   main                 fast-forward to upstream/main (never a commit of ours)
#   pr/visibility-hooks  rebased on main, tests run
#   plus                 merges main, then pr/visibility-hooks, tests run, upstream's files still upstream's
# Run by .github/workflows/sync-upstream.yml, which pushes the three branches at once if this succeeds.
# Locally (Git Bash, LuaJIT on PATH or through mise) it leaves the branches updated here, unpushed.
#
# Environment: FORCE=true runs even when plus already holds upstream/main.
# Outputs (to $GITHUB_OUTPUT when set): changed, version, old_pr.
# On failure, $SYNC_REPORT (default: sync-report.md in the temp folder) says what to do by hand.
set -euo pipefail

UPSTREAM_URL=${UPSTREAM_URL:-https://github.com/malkkav/FlareUI.git}
REPORT=${SYNC_REPORT:-${RUNNER_TEMP:-${TMPDIR:-/tmp}}/sync-report.md}
OUT=${GITHUB_OUTPUT:-/dev/null}
# files that must stay byte for byte upstream's on both branches (CLAUDE.md)
UPSTREAM_FILES=(tools/tests/visibility-fades.lua tools/tests/unitframes-live.lua Locales/enUS.lua)

say() { printf '%s\n' "$*"; }
fail() {
    printf '%s\n' "$@" > "$REPORT"
    printf '\n::error title=Upstream sync stopped::%s\n' "$1"
    exit 1
}

if command -v luajit >/dev/null 2>&1; then LUAJIT=(luajit)
elif command -v mise >/dev/null 2>&1; then LUAJIT=(mise exec luajit@2.1.1744318430 -- luajit)
else fail "LuaJIT not found (PATH or mise)."; fi

run_tests() {
    local branch=$1 failed=() test
    for test in tools/tests/*.lua; do
        [[ $test == tools/tests/perf-helpers.lua ]] && continue
        "${LUAJIT[@]}" "$test" >/dev/null 2>"$REPORT.err" || { failed+=("$test"); cat "$REPORT.err" >&2; }
    done
    # FlareUIPlus (plus only) runs its tests from its own folder
    for test in FlareUIPlus/tests/*.lua; do
        [[ -f $test ]] || continue
        (cd FlareUIPlus && "${LUAJIT[@]}" "${test#FlareUIPlus/}") >/dev/null 2>"$REPORT.err" ||
            { failed+=("$test"); cat "$REPORT.err" >&2; }
    done
    if (( ${#failed[@]} )); then
        fail "Tests fail on \`$branch\` after the sync." "" \
             "$(printf -- '- `%s`\n' "${failed[@]}")" "" \
             "Nothing was pushed. Reproduce locally: \`bash tools/sync-upstream.sh\`, then fix on \`$branch\`."
    fi
    say "  tests: all pass on $branch"
}

same_as_main() {
    local branch=$1
    if ! git diff --quiet main "$branch" -- "${UPSTREAM_FILES[@]}"; then
        fail "\`$branch\` changes upstream's own files." "" \
             "$(git diff --stat main "$branch" -- "${UPSTREAM_FILES[@]}")" "" \
             "They must stay identical to \`main\` (CLAUDE.md): move our part into a test file of our own."
    fi
}

conflict() {   # what, branch, onto (rebase main | merge <branch>)
    local files
    files=$(git diff --name-only --diff-filter=U | sed 's/^/- `/; s/$/`/')
    git "${3%% *}" --abort || true   # leave the tree clean; the local run below starts it again
    fail "\`$1\` stops on a conflict." "" "$files" "" \
         "Nothing was pushed. Resolve it locally (rerere remembers the answer):" "" \
         '```' \
         'git fetch --no-tags upstream; git fetch origin' \
         "git checkout $2 && git $3" \
         '```' "" \
         "Then run the tests, push as CLAUDE.md says, and run this workflow again."
}

git diff --quiet && git diff --cached --quiet ||
    fail "The working tree has changes: commit or stash them first."
git remote get-url upstream >/dev/null 2>&1 || git remote add upstream "$UPSTREAM_URL"
git fetch --no-tags --quiet upstream main
git fetch --no-tags --quiet origin main plus pr/visibility-hooks
# the branches are rebuilt from origin's: a local commit not pushed yet would be lost
for b in main plus pr/visibility-hooks; do
    if git rev-parse --verify --quiet "refs/heads/$b" >/dev/null &&
       [[ -n $(git rev-list "origin/$b..$b") ]]; then
        fail "Local \`$b\` has commits that origin doesn't: push them first (or run this from a fresh clone)."
    fi
done
up=$(git rev-parse upstream/main)

if git merge-base --is-ancestor "$up" origin/plus && [[ ${FORCE:-false} != true ]]; then
    say "plus already holds upstream/main ($(git log -1 --format='%h %s' "$up")): nothing to do."
    echo "changed=false" >> "$OUT"
    exit 0
fi
say "upstream/main: $(git log -1 --format='%h %s' "$up")"

# main: fast-forward only
git merge-base --is-ancestor origin/main "$up" ||
    fail "\`main\` has commits that upstream doesn't." "" \
         "\`main\` must stay an exact mirror of upstream. Look at \`git log upstream/main..origin/main\`."
git checkout --quiet --detach
git branch --force main "$up"
say "main: $(git log -1 --format='%h' origin/main) -> $(git log -1 --format='%h' "$up")"

# pr/visibility-hooks: rebased on main
old_pr=$(git rev-parse origin/pr/visibility-hooks)
git checkout --quiet -B pr/visibility-hooks "$old_pr"
git rebase --quiet main || { conflict "Rebasing pr/visibility-hooks on main" pr/visibility-hooks "rebase main"; }
say "pr/visibility-hooks: $(git log -1 --format='%h' "$old_pr") -> $(git log -1 --format='%h')"
run_tests pr/visibility-hooks
same_as_main pr/visibility-hooks

# plus: merges, never a rebase
git checkout --quiet -B plus origin/plus
git merge --no-edit --quiet main || { conflict "Merging main into plus" plus "merge main"; }
git merge --no-edit --quiet pr/visibility-hooks ||
    { conflict "Merging pr/visibility-hooks into plus" plus "merge pr/visibility-hooks"; }
say "plus: $(git log -1 --format='%h' origin/plus) -> $(git log -1 --format='%h')"
run_tests plus
same_as_main plus

version=$(sed -n 's/^## Version: *//p' FlareUI.toc | tr -d '\r' | head -n 1)
{ echo "changed=true"; echo "version=$version"; echo "old_pr=$old_pr"; } >> "$OUT"
say "Done: FlareUI $version on plus, nothing pushed yet."
