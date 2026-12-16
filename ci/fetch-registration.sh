#!/usr/bin/env bash
# fetch-registration: the fetch rule's fixed-output fetch is registered in the store, so a warm eval
# past `tarball-ttl` needs no network (den #808), and a read-only eval on a cold store serves it.
# Self-contained: a tarball served from a local HTTP server, an isolated store and tarball cache per
# arm, `tarball-ttl 0`.
#
#   wrapped (the rule: `fetchTarball`, returned once `builtins.path` has registered it): cold with the
#     server up, then warm with the server STOPPED. Warm must succeed with 0 unpack/download events.
#     Gates on every evaluator.
#   bare (the old rule: `fetchTarball` alone), the negative control: cold, then warm with the server
#     up. On an affected evaluator warm re-downloads (>0 events), and that is asserted. Lix registers
#     the bare result itself and is not affected, so there the count is reported and not asserted.
#   read-only: each form under `nix-instantiate --eval` on its own cold store, the server up. Nothing
#     is registered there, and Determinate with lazy trees on refuses an unregistered path, so a rule
#     returning `builtins.path`'s result reds.
#
# Every cold eval must log at least one event, so a 0 elsewhere is a reading and not a dead pattern.
#
# `nix` is whichever evaluator the column installed.
set -euo pipefail

d=$(mktemp -d)
srv=
cleanup() {
  [ -n "$srv" ] && kill "$srv" 2>/dev/null || true
  chmod -R u+w "$d" 2>/dev/null || true
  rm -rf "$d"
}
trap cleanup EXIT

mkdir -p "$d/www/fixture-1"
echo "fetch-registration fixture" > "$d/www/fixture-1/a.txt"
tar -C "$d/www" -czf "$d/www/fixture.tar.gz" fixture-1
hash=$(nix-hash --type sha256 --base32 "$d/www/fixture-1")
port=$(python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')
url="http://127.0.0.1:$port/fixture.tar.gz"

python3 -m http.server "$port" --bind 127.0.0.1 --directory "$d/www" > "$d/http.log" 2>&1 &
srv=$!
for _ in $(seq 50); do curl -sf -o /dev/null "$url" && break; sleep 0.1; done
curl -sf -o /dev/null "$url"

fetch="builtins.fetchTarball { url = \"$url\"; sha256 = \"$hash\"; }"
declare -A expr=(
  [bare]="$fetch"
  [wrapped]="let tarball = $fetch; in builtins.seq (builtins.path { name = \"source\"; sha256 = \"$hash\"; path = tarball; }) tarball"
)

# One eval of arm $1 into its own store and cache; prints its unpack/download event count and
# returns the eval's own exit status.
evalArm() {
  local arm=$1 log=$2 rc=0
  XDG_CACHE_HOME="$d/$arm/cache" nix --extra-experimental-features nix-command \
    --store "$d/$arm/store" eval --raw --impure -vv \
    --option tarball-ttl 0 --option substituters '' \
    --expr "builtins.readFile ((${expr[$arm]}) + \"/a.txt\")" > "$d/$log.out" 2> "$d/$log.err" || rc=$?
  grep -cE "(unpacking|downloading) '$url" "$d/$log.err" || true
  return "$rc"
}

version=$(nix --version | head -1)
echo "evaluator: $version"
fail=0

for arm in bare wrapped; do
  n=$(evalArm "$arm" "$arm-cold") || { echo "RED: $arm cold eval failed"; cat "$d/$arm-cold.err" >&2; exit 1; }
  echo "$arm cold: $n events"
  [ "$n" -gt 0 ] || { echo "RED: $arm cold logged no event, so the event pattern matches nothing"; fail=1; }
done

for arm in bare wrapped; do
  if XDG_CACHE_HOME="$d/ro-$arm/cache" nix-instantiate --eval --store "$d/ro-$arm/store" \
    --option substituters '' --expr "builtins.readFile ((${expr[$arm]}) + \"/a.txt\")" \
    > "$d/ro-$arm.out" 2> "$d/ro-$arm.err" \
    && [ "$(cat "$d/ro-$arm.out")" = '"fetch-registration fixture\n"' ]; then
    echo "$arm read-only cold: served"
  else
    echo "RED: $arm read-only cold eval was not served"; tail -5 "$d/ro-$arm.err" >&2; fail=1
  fi
done

n=$(evalArm bare bare-warm) || { echo "RED: bare warm eval failed with the server up"; cat "$d/bare-warm.err" >&2; exit 1; }
echo "bare warm (server up): $n events"
case "$version" in
  *Lix*) echo "negative control not asserted: Lix registers the bare fetch itself" ;;
  *) [ "$n" -gt 0 ] || { echo "RED: negative control: the bare fetch did not re-download warm, so this check cannot tell the rule from it"; fail=1; } ;;
esac

kill "$srv"; wait "$srv" 2>/dev/null || true; srv=
if curl -sf -o /dev/null "$url"; then echo "RED: the server is still up"; exit 1; fi

if n=$(evalArm wrapped wrapped-warm); then
  echo "wrapped warm (server stopped): $n events"
  [ "$n" -eq 0 ] || { echo "RED: the rule's fetch was not served from the store warm"; fail=1; }
else
  echo "RED: wrapped warm eval failed with the server stopped"; tail -5 "$d/wrapped-warm.err" >&2; fail=1
fi
[ "$(cat "$d/wrapped-warm.out" 2>/dev/null)" = "fetch-registration fixture" ] || { echo "RED: wrapped warm read the wrong content"; fail=1; }

exit "$fail"
