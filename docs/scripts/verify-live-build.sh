#!/usr/bin/env bash
# verify-live-build.sh [--retry N --wait S] URL EXPECTED — read URL/build.json and compare the commit it
# records with EXPECTED.
#
# URL is the site root (https://gen.wtf, https://gen-framework.com, or file:///…/docs/dist for a local
# build). EXPECTED is a full 40-hex commit, or any revision git resolves in the current repository
# (origin/main, a tag, a short sha). Run it after a docs-pages deploy or a manual gen-framework.com sync.
#
# Exit 0: the site serves EXPECTED, built from a clean tree.
# Exit 1: the site serves another commit, or a build from a tree with uncommitted changes.
# Exit 2: usage, or EXPECTED does not resolve to a commit.
# Exit 3: could not measure — the fetch failed, the body is not a build.json, or curl/jq/git is missing.
#         Never read as a match: a site without build.json predates it or is not this site.
#
# --retry N --wait S: on exit 1 or 3, read again up to N more times, S seconds apart, and exit with the
# last reading. For a deploy, whose CDN can serve the previous build (or no build.json) for a short
# while after the upload returns. Exit 2 is never retried.
set -euo pipefail

usage() {
  sed -n '2,17p' "$0" >&2
  exit 2
}
retry=0
wait_s=30
while [[ $# -gt 0 && $1 == --* ]]; do
  case "$1" in
    --retry) [[ ${2:-} =~ ^[0-9]+$ ]] || usage; retry=$2; shift 2 ;;
    --wait) [[ ${2:-} =~ ^[0-9]+$ ]] || usage; wait_s=$2; shift 2 ;;
    *) usage ;;
  esac
done
[[ $# -eq 2 ]] || usage

if [[ $retry -gt 0 ]]; then
  for ((attempt = 0; attempt <= retry; attempt++)); do
    rc=0
    "$BASH" "$0" "$1" "$2" || rc=$?
    if [[ $rc -eq 0 || $rc -eq 2 ]]; then exit "$rc"; fi
    if [[ $attempt -lt $retry ]]; then
      echo "verify-live-build: attempt $((attempt + 1)) of $((retry + 1)) read exit $rc; again in ${wait_s}s" >&2
      sleep "$wait_s"
    fi
  done
  echo "verify-live-build: exit $rc after $((retry + 1)) attempts" >&2
  exit "$rc"
fi

url=${1%/}
expected=$2

for tool in curl jq; do
  command -v "$tool" >/dev/null || {
    echo "verify-live-build: $tool is not on PATH" >&2
    exit 3
  }
done

if [[ ! $expected =~ ^[0-9a-f]{40}$ ]]; then
  command -v git >/dev/null || {
    echo "verify-live-build: '$expected' is not a 40-hex commit, and git is not on PATH to resolve it" >&2
    exit 3
  }
  resolved=$(git rev-parse --verify --quiet "${expected}^{commit}") || {
    echo "verify-live-build: '$expected' does not resolve to a commit in $(pwd)" >&2
    exit 2
  }
  expected=$resolved
fi

# A cache-busting query and no-cache, so a CDN copy from before the deploy is not read as the deploy.
body=$(curl -fsSL --max-time 30 -H 'Cache-Control: no-cache' "$url/build.json?verify=$(date +%s)" 2>&1) || {
  echo "verify-live-build: could not fetch $url/build.json: $body" >&2
  exit 3
}

fields=$(jq -r '
  if (.commit | type) != "string" or (.commit | test("^[0-9a-f]{40}$") | not) then error("commit is not a 40-hex string")
  elif (.dirty | type) != "boolean" then error("dirty is not a boolean")
  elif (.builtAt | type) != "string" then error("builtAt is not a string")
  else "\(.commit) \(.dirty) \(.builtAt)" end
' <<<"$body" 2>&1) || {
  echo "verify-live-build: $url/build.json is not a build record: $fields" >&2
  exit 3
}
read -r commit dirty built <<<"$fields"

echo "live:     $commit (dirty: $dirty), built $built"
echo "expected: $expected"
if [[ $commit != "$expected" ]]; then
  echo "verify-live-build: MISMATCH — $url serves $commit, not $expected" >&2
  exit 1
fi
if [[ $dirty != false ]]; then
  echo "verify-live-build: $url serves a build of $commit with uncommitted changes, which is not that commit" >&2
  exit 1
fi
echo "verify-live-build: $url serves $expected"
