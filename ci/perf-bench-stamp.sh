# The PERF-BENCH report stamp: the provenance line `perf-bench --update` writes at the head of the
# <!-- BEGIN PERF-BENCH --> block, and the check that the committed block carries one.
#
#   perf-bench-stamp.sh rev REV                        exit 0 if REV is a stampable hub commit, else 2 (run before measuring)
#   perf-bench-stamp.sh line REV DATE EVALUATOR        print the stamp line, or exit 2 naming the bad field
#   perf-bench-stamp.sh splice FILE REPORT REV DATE EVALUATOR
#                                                      replace FILE's PERF-BENCH block with the stamp and REPORT
#   perf-bench-stamp.sh check FILE                     exit 0 if FILE's block opens on a well-formed stamp or
#                                                      on the legacy marker, 1 if it does not, 2 if FILE is unreadable
#   perf-bench-stamp.sh selftest                       run the writer and the check on fixtures, both arms
#
# REV is the hub commit the bench measured: 40 lowercase hex, with `-dirty` when the measured tree carried
# uncommitted edits (the usual case for a ratchet, which records its bounds and its report in one change).
# DATE is the UTC day of the run, YYYY-MM-DD. EVALUATOR is `nix-instantiate --version` as the bench read it.
#
# The stamp records provenance only. Nothing here compares figures against a fresh run, and a report
# is never failed for being old: a newer report replaces it (ruling 2026-12-24, benchmarks stay dated
# and non-gating).
set -euo pipefail

PREFIX='> Report stamp:'

# The block written before the writer stamped anything. It names where that report came from: the
# commit that landed it and that commit's date, and the evaluator its own identity line records. It is
# accepted verbatim, and only above the report it was written for: the block's body (every line after
# the marker, up to END) must hash to LEGACY_SHA256, the body aab7bac landed, byte for byte. A new
# report, an edited figure or a formatter re-pad under the marker is refused; the remedy is an
# `--update`, which replaces the marker with a stamp.
LEGACY='> Report stamp: legacy, unstamped. This report predates the `--update` stamp; it landed in hub commit `aab7bac` on 2026-10-12 and was measured with `nix-instantiate (Nix) 2.34.8` (its identity line below).'
LEGACY_SHA256=8ee7b80de08b32b130fd270c3f00e86c38312cb22ea5dc1b7bcba1e861972b1e

REV_RE='^[0-9a-f]{40}(-dirty)?$'
DATE_RE='^(19|20)[0-9]{2}-(0[1-9]|1[0-2])-(0[1-9]|[12][0-9]|3[01])$'
EVAL_RE='^nix-instantiate [^`]*[0-9]+\.[0-9]+[^`]*$'
STAMP_RE='^> Report stamp: measured at hub commit `([0-9a-f]{40}(-dirty)?)` on ((19|20)[0-9]{2}-(0[1-9]|1[0-2])-(0[1-9]|[12][0-9]|3[01])) \(UTC\) with `(nix-instantiate [^`]*[0-9]+\.[0-9]+[^`]*)`\.$'

usage() {
  sed -n '4,11p' "${BASH_SOURCE[0]}" >&2
  exit 2
}

check_rev() {
  [[ $1 =~ $REV_RE ]] || {
    echo "perf-bench-stamp: hub commit '$1' is not 40 lowercase hex (with an optional -dirty); run the bench from a git checkout of the hub" >&2
    return 2
  }
}

stamp_line() {
  local rev=$1 day=$2 ev=$3
  check_rev "$rev" || return 2
  [[ $day =~ $DATE_RE ]] || {
    echo "perf-bench-stamp: date '$day' is not YYYY-MM-DD" >&2
    return 2
  }
  [[ $ev =~ $EVAL_RE ]] || {
    echo "perf-bench-stamp: evaluator '$ev' is not a nix-instantiate version line" >&2
    return 2
  }
  printf '%s measured at hub commit `%s` on %s (UTC) with `%s`.\n' "$PREFIX" "$rev" "$day" "$ev"
}

# Write the block as BEGIN, a blank line, the stamp, REPORT (which opens on a blank line), a blank line
# for mdformat, END. The stamp is made before the file is touched, so a bad field leaves FILE as it was.
splice() {
  local file=$1 report=$2 line
  line=$(stamp_line "$3" "$4" "$5") || return 2
  if [[ ! -r $report ]]; then
    echo "perf-bench-stamp: report '$report' is unreadable" >&2
    return 2
  fi
  if [[ $(grep -c '<!-- BEGIN PERF-BENCH -->' "$file") -ne 1 || $(grep -c '<!-- END PERF-BENCH -->' "$file") -ne 1 ]]; then
    echo "perf-bench-stamp: $file needs exactly one BEGIN and one END PERF-BENCH marker" >&2
    return 2
  fi
  awk -v rep="$report" -v stamp="$line" '
    /<!-- BEGIN PERF-BENCH -->/ { print; print ""; print stamp; while ((getline l < rep) > 0) print l; print ""; skip=1; next }
    /<!-- END PERF-BENCH -->/   { skip=0 }
    !skip { print }
  ' "$file" >"$file.tmp"
  mv "$file.tmp" "$file"
}

# 0: the block's first non-blank line is a well-formed stamp or the legacy marker above its own report
# body, and no other line in the file starts with the stamp prefix. 1: anything else, with the reason. 2: FILE cannot be read.
check() {
  local file=$1 begin end first n body
  if [[ ! -r $file ]]; then
    echo "perf-bench-stamp: cannot read '$file'" >&2
    return 2
  fi
  begin=$(grep -c '<!-- BEGIN PERF-BENCH -->' "$file" || true)
  end=$(grep -c '<!-- END PERF-BENCH -->' "$file" || true)
  if [[ $begin -ne 1 || $end -ne 1 ]]; then
    echo "STAMP: $file has $begin BEGIN and $end END PERF-BENCH markers; exactly one of each is required"
    return 1
  fi
  first=$(awk '/<!-- BEGIN PERF-BENCH -->/ { inb=1; next } /<!-- END PERF-BENCH -->/ { exit } inb && NF { print; exit }' "$file")
  n=$(grep -c -F -- "$PREFIX" "$file" || true)
  if [[ $n -ne 1 ]]; then
    echo "STAMP: $file has $n lines carrying '$PREFIX'; exactly one, at the head of the PERF-BENCH block, is required"
    return 1
  fi
  if [[ $first == "$LEGACY" ]]; then
    body=$(awk '/<!-- BEGIN PERF-BENCH -->/ { inb=1; next } /<!-- END PERF-BENCH -->/ { exit } inb && !seen && NF { seen=1; next } inb && seen { print }' "$file" | sha256sum)
    body=${body%% *}
    if [[ $body != "$LEGACY_SHA256" ]]; then
      echo "STAMP: the legacy marker sits above a report body with sha256 $body, not the $LEGACY_SHA256 it was written for; regenerate the block with --update"
      return 1
    fi
    echo "STAMP: legacy marker (unstamped report, landed in aab7bac on 2026-10-12; body sha256 matches)"
    return 0
  fi
  if [[ $first =~ $STAMP_RE ]]; then
    echo "STAMP: hub commit ${BASH_REMATCH[1]}, measured ${BASH_REMATCH[3]} (UTC), evaluator ${BASH_REMATCH[7]}"
    return 0
  fi
  echo "STAMP: the PERF-BENCH block opens on a line that is neither a well-formed stamp nor the legacy marker:"
  echo "  $first"
  return 1
}

# The writer and the check on fixtures, every arm in one run. A well-formed splice must be accepted and
# must carry the report unchanged; each planted defect must be refused; a bad field must leave the target
# untouched. Any arm that reads otherwise fails the selftest by name.
selftest() {
  local t ok=0 bad=0 rev ev
  SELFTEST_TMP=$(mktemp -d)
  trap 'rm -rf "$SELFTEST_TMP"' EXIT
  t=$SELFTEST_TMP
  rev=0123456789abcdef0123456789abcdef01234567
  ev='nix-instantiate (Nix) 2.34.8'
  printf '# doc\n\nbefore\n\n<!-- BEGIN PERF-BENCH -->\n\nold report\n\n<!-- END PERF-BENCH -->\n\nafter\n' >"$t/doc.md"
  printf '\n## gen module-system perf bench (fixture)\n\n| a | b |\n|---|---:|\n| x | 1 |\n\nALL GATES PASSED (fixture)\n' >"$t/report.md"

  arm() { # arm NAME EXPECTED-RC CMD...
    local name=$1 want=$2 rc=0
    shift 2
    "$@" >"$t/out" 2>&1 || rc=$?
    if [[ $rc -eq $want ]]; then
      ok=$((ok + 1))
      echo "ok   $name (exit $rc)"
    else
      bad=$((bad + 1))
      echo "FAIL $name: exit $rc, expected $want"
      sed 's/^/     /' "$t/out"
    fi
  }
  # mutate NAME: copy the spliced fixture, apply a sed edit, and refuse an edit that changed nothing.
  mutate() {
    cp "$t/stamped.md" "$t/$1.md"
    sed -i -E "$2" "$t/$1.md"
    if cmp -s "$t/stamped.md" "$t/$1.md"; then
      bad=$((bad + 1))
      echo "FAIL seed $1: the edit changed nothing, so its arm would not discriminate"
    fi
  }

  cp "$t/doc.md" "$t/stamped.md"
  arm "writer: splice a well-formed stamp" 0 splice "$t/stamped.md" "$t/report.md" "$rev" 2026-12-24 "$ev"
  arm "check: the spliced fixture is accepted" 0 check "$t/stamped.md"
  # The report must arrive unchanged, between the stamp and END, and the text outside the block must stay.
  awk '/^> Report stamp:/ { inb=1; next } /<!-- END PERF-BENCH -->/ { inb=0 } inb { print }' "$t/stamped.md" >"$t/carried"
  printf '%s\n' "$(cat "$t/report.md")" >"$t/expected"
  echo >>"$t/expected"
  arm "writer: the report is carried byte for byte" 0 cmp "$t/expected" "$t/carried"
  arm "writer: text before the block is kept" 0 grep -qx before "$t/stamped.md"
  arm "writer: text after the block is kept" 0 grep -qx after "$t/stamped.md"
  arm "writer: the old report is gone" 1 grep -qx 'old report' "$t/stamped.md"
  cp "$t/doc.md" "$t/dirty.md"
  arm "writer: a -dirty commit is stamped" 0 splice "$t/dirty.md" "$t/report.md" "$rev-dirty" 2026-12-24 "$ev"
  arm "check: a -dirty stamp is accepted" 0 check "$t/dirty.md"
  cp "$t/doc.md" "$t/lix.md"
  arm "writer: a Lix version line is stamped" 0 splice "$t/lix.md" "$t/report.md" "$rev" 2026-12-24 'nix-instantiate (Lix, like Nix) 2.93.3'
  arm "check: a Lix stamp is accepted" 0 check "$t/lix.md"

  for f in "short commit|${rev:0:39}" "empty commit|" "uppercase commit|${rev^^}"; do
    cp "$t/doc.md" "$t/refused.md"
    arm "writer: refuses ${f%%|*}" 2 splice "$t/refused.md" "$t/report.md" "${f#*|}" 2026-12-24 "$ev"
    arm "writer: ${f%%|*} leaves the file untouched" 0 cmp "$t/doc.md" "$t/refused.md"
  done
  cp "$t/doc.md" "$t/refused.md"
  arm "writer: refuses an impossible date" 2 splice "$t/refused.md" "$t/report.md" "$rev" 2026-13-01 "$ev"
  arm "writer: refuses an empty evaluator" 2 splice "$t/refused.md" "$t/report.md" "$rev" 2026-12-24 ""
  arm "writer: refuses an unreadable report" 2 splice "$t/refused.md" "$t/absent.md" "$rev" 2026-12-24 "$ev"
  arm "writer: the refusals left the file untouched" 0 cmp "$t/doc.md" "$t/refused.md"
  printf 'no markers\n' >"$t/nomark.md"
  arm "writer: refuses a file without markers" 2 splice "$t/nomark.md" "$t/report.md" "$rev" 2026-12-24 "$ev"

  arm "check: the stock fixture (no stamp) is refused" 1 check "$t/doc.md"
  mutate missing '/^> Report stamp:/d'
  arm "check: a deleted stamp is refused" 1 check "$t/missing.md"
  mutate shortsha 's/`([0-9a-f]{39})[0-9a-f]`/`\1`/'
  arm "check: a 39-hex commit is refused" 1 check "$t/shortsha.md"
  mutate baddate 's/on 2026-12-24/on 2026-12-32/'
  arm "check: an impossible date is refused" 1 check "$t/baddate.md"
  mutate noeval 's/with `[^`]*`\./with ``./'
  arm "check: an empty evaluator is refused" 1 check "$t/noeval.md"
  mutate moved '/^> Report stamp:/{h;d}; /^## gen module-system/{G}'
  arm "check: a stamp that is not the block's first line is refused" 1 check "$t/moved.md"
  mutate twice 's/^after$/> Report stamp: measured at hub commit `'"$rev"'` on 2026-12-24 (UTC) with `'"$ev"'`./'
  arm "check: a second stamp line is refused" 1 check "$t/twice.md"
  mutate twoblocks 's/^after$/<!-- BEGIN PERF-BENCH -->\n<!-- END PERF-BENCH -->/'
  arm "check: a second block is refused" 1 check "$t/twoblocks.md"
  { sed -n '1,5p' "$t/doc.md"; echo; echo "$LEGACY"; sed -n '6,$p' "$t/doc.md"; } >"$t/legacy.md"
  arm "check: the legacy marker above another body than aab7bac's is refused" 1 check "$t/legacy.md"
  # The remaining legacy arms bind the marker to the fixture's own body, as LEGACY_SHA256 binds it to
  # the real report's.
  local real_sha=$LEGACY_SHA256
  LEGACY_SHA256=$(printf '\nold report\n\n' | sha256sum)
  LEGACY_SHA256=${LEGACY_SHA256%% *}
  arm "check: the legacy marker above its own body is accepted" 0 check "$t/legacy.md"
  sed 's/^old report$/old report, one figure edited/' "$t/legacy.md" >"$t/legacy-edited.md"
  arm "check: the legacy marker above an edited body is refused" 1 check "$t/legacy-edited.md"
  sed 's/`aab7bac`/`aab7bad`/' "$t/legacy.md" >"$t/legacy-moved.md"
  arm "check: a legacy marker with other provenance is refused" 1 check "$t/legacy-moved.md"
  LEGACY_SHA256=$real_sha
  arm "check: an unreadable file is not a pass" 2 check "$t/absent.md"

  echo "selftest: $ok arms as expected, $bad not"
  [[ $bad -eq 0 && $ok -gt 0 ]]
}

case "${1:-}" in
  rev)
    [[ $# -eq 2 ]] || usage
    check_rev "$2"
    ;;
  line)
    [[ $# -eq 4 ]] || usage
    stamp_line "$2" "$3" "$4"
    ;;
  splice)
    [[ $# -eq 6 ]] || usage
    splice "$2" "$3" "$4" "$5" "$6"
    ;;
  check)
    [[ $# -eq 2 ]] || usage
    check "$2"
    ;;
  selftest)
    [[ $# -eq 1 ]] || usage
    selftest
    ;;
  *) usage ;;
esac
