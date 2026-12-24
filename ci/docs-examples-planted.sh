# The arms of the docs-examples planted-failure checks (`docs-examples-planted.nix`).
# Run as `bash docs-examples-planted.sh <case>` from a writable copy of the repository, on a store
# that already holds every root-lock source, with DOCS_NIX and DOCS_NIX_VERSION set.
# Each case runs its control arm, then its planted arm, and exits non-zero naming the arm that
# read otherwise than expected.
set -euo pipefail

case=$1
label=setup
page=docs/src/content/docs/features/incremental.mdx
export GIT_AUTHOR_NAME=docs-examples GIT_AUTHOR_EMAIL=docs-examples@localhost
export GIT_COMMITTER_NAME=docs-examples GIT_COMMITTER_EMAIL=docs-examples@localhost
# Fixed dates, so a commit's id (which the checker prints) is a function of its tree and the log
# is the same on every build.
export GIT_AUTHOR_DATE=2000-01-01T00:00:00Z GIT_COMMITTER_DATE=2000-01-01T00:00:00Z

fail() {
  echo "PLANTED CHECK FAILED ($case / $label): $*" >&2
  exit 1
}

# The checker, as the app runs it. `label` names the arm; `rc` and its output file are read by
# `expect_rc`, `expect` and `refuse`.
run() {
  label=$1
  shift
  echo "── $case / $label: python3 ci/docs-examples.py $*"
  rc=0
  python3 ci/docs-examples.py "$@" > "$TMPDIR/$label.out" 2>&1 || rc=$?
  cat "$TMPDIR/$label.out"
  echo "── $case / $label: exit $rc"
}
expect_rc() { [ "$rc" -eq "$1" ] || fail "exit $rc, expected $1"; }
expect() { grep -Fq -- "$1" "$TMPDIR/$label.out" || fail "the output lacks: $1"; }
refuse() { ! grep -Fq -- "$1" "$TMPDIR/$label.out" || fail "the output carries: $1"; }

# Apply a sed edit and refuse one that changed nothing: a seed that no-ops would leave the
# planted arm green and read as a cell that cannot discriminate.
seed() {
  cp "$1" "$TMPDIR/seed.before"
  sed -i "$2" "$1"
  ! cmp -s "$1" "$TMPDIR/seed.before" || fail "the seed did not change $1: $2"
  git --no-pager diff --stat -- "$1"
}
commit() { git commit -q -a -m "$1"; }
# How many lines of the arm's output carry a fixed string.
count() { grep -Fc -- "$1" "$TMPDIR/$label.out" || true; }

# The number of checked transcripts, read from the checker's own PILOT table, so a new
# checked transcript needs no edit here.
n=$(python3 -c 'import runpy; print(sum(map(len, runpy.run_path("ci/docs-examples.py")["PILOT"].values())))')
[ "$n" -gt 1 ] || fail "PILOT names $n checked transcripts"

git init -q -b main .
git add -A
commit "the tree under test"

case "$case" in
  transcript)
    label=control
    run control
    expect_rc 0
    expect "checked: $n selected, $n matched, 0 failed"

    label=planted
    seed "$page" 's/^  "warm": "30d"$/  "warm": "31d"/'
    run planted
    expect_rc 1
    expect "transcript mismatch"
    expect '-  "warm": "31d"'
    expect '+  "warm": "30d"'
    expect "checked: $n selected, $((n - 1)) matched, 1 failed"
    git checkout -q -- "$page"

    # A transcript printing a stale value above the right one: a plain JSON parse keeps the last
    # key and would match, so the printed side must refuse the repeated key.
    label=planted-duplicate-key
    seed docs/src/content/docs/understand/rules.mdx 's/^{"flag":"U","undefinedAtoms":\["primary:east","primary:west"\]}$/{"flag":"T","flag":"U","undefinedAtoms":["primary:east","primary:west"]}/'
    run planted-duplicate-key --page understand/rules
    expect_rc 1
    expect "duplicate key 'flag' in the printed JSON"
    expect " matched, 1 failed"
    ;;

  hub-lib)
    # Both arms edit lib/compose.nix and select by --changed-since, so the arms differ only in
    # what the edit does: a comment, then dropping the `edits.modules` append `override` relies on.
    label=control
    printf '# docs-examples control: a comment-only library edit\n' >> lib/compose.nix
    commit "control: comment-only library edit"
    run control --changed-since HEAD~1
    expect_rc 0
    expect "lib/compose.nix: hub source changed since HEAD~1"
    expect "checked: $n selected, $n matched, 0 failed"

    label=planted
    git reset -q --hard HEAD~1
    seed lib/compose.nix 's/modules = (orig\.modules or \[ \]) ++ (edits\.modules or \[ \]);/modules = (orig.modules or [ ]);/'
    commit "planted: override drops edits.modules"
    run planted --changed-since HEAD~1
    expect_rc 1
    expect "lib/compose.nix: hub source changed since HEAD~1"
    expect "features/incremental:"
    expect "transcript mismatch"
    expect '-  "warm": "30d"'
    expect '+  "warm": "7d"'
    expect "checked: $n selected, $((n - 1)) matched, 1 failed"

    # The same committed break, reverted on disk only: selection would read the disk (no change
    # since HEAD~1) while evaluation reads HEAD (broken), so it must refuse before selecting.
    label=planted-dirty
    git show HEAD~1:lib/compose.nix > lib/compose.nix
    git diff --quiet -- lib/compose.nix && fail "the revert did not change lib/compose.nix"
    run planted-dirty --changed-since HEAD~1
    expect_rc 1
    expect "commit library changes before checking the locked hub"
    refuse "checked: "
    ;;

  unpinned)
    label=control
    run control --page features/incremental
    expect_rc 0
    expect "checked: 1 selected, 1 matched, 0 failed"

    label=planted
    seed "$page" 's|^  same = warm\.values == cold\.values;$|  same = builtins.seq (builtins.fetchTarball "https://github.com/sini/gen-prelude/archive/main.tar.gz") (warm.values == cold.values);|'
    run planted --page features/incremental
    expect_rc 1
    expect "unpinned input refused by pure evaluation"
    expect "in pure evaluation mode, 'fetchTarball' requires a 'sha256' argument"
    expect "checked: 1 selected, 0 matched, 1 failed"
    ;;

  prose)
    # The control is a comment-only edit inside a checked fence, which must name that one fence
    # and select and match; the planted arms are prose outside every fence, above a checked
    # fence and at the page's end, which must select nothing.
    label=control
    seed "$page" '/^```nix title="warm-edit.nix"$/a # docs-examples control: a comment-only fence edit'
    run control --changed-since HEAD
    expect_rc 0
    expect "checked fence warm-edit.nix changed since HEAD"
    [ "$(count ": checked fence ")" -eq 1 ] || fail "the edit named $(count ": checked fence ") changed fences, not 1"
    expect "checked: $n selected, $n matched, 0 failed"
    git checkout -q -- "$page"

    # Prose inserted ABOVE a checked fence moves every fence below it: selection compares
    # content, not position, so this selects nothing either.
    label=planted-above
    seed "$page" '/^```nix title="warm-edit.nix"$/i A prose line inserted above the checked fence.\n'
    run planted-above --changed-since HEAD
    expect_rc 0
    expect "no checked fence and no hub source changed since HEAD"
    expect "checked: 0 selected, 0 matched, 0 failed"
    refuse ": matched"
    refuse "NOT evaluated ("
    git checkout -q -- "$page"

    label=planted
    cp "$page" "$TMPDIR/seed.before"
    printf '\nA prose-only sentence the lane must not evaluate.\n' >> "$page"
    ! cmp -s "$page" "$TMPDIR/seed.before" || fail "the prose edit did not change $page"
    run planted --changed-since HEAD
    expect_rc 0
    expect "no checked fence and no hub source changed since HEAD"
    expect "checked: 0 selected, 0 matched, 0 failed"
    refuse ": matched"
    refuse "nix (Nix)"
    refuse "NOT evaluated (" # a prose edit changes no fence, so none is listed
    ;;

  *)
    label=setup
    fail "unknown case"
    ;;
esac
echo "── $case: control and planted arms read as expected"
