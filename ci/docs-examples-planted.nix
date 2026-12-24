# The docs-examples lane's planted failures: one check per failure the lane exists to catch,
# each a CONTROL arm and a PLANTED arm run in one build (`docs-examples-planted.sh` holds the
# arms). The control must pass and the planted arm must fail with its own message; either arm
# reading otherwise reds the check. A seed that leaves the tree unchanged reds too, because a
# planted arm that edits nothing would read as a working refusal.
#
# ★ IN THE BUILD SANDBOX, BY THE PINNED EVALUATOR. The checker runs as the app runs it, from a
# copy of this tree committed to a scratch git repository, against the hub at that commit and
# with `DOCS_NIX` set to the upstream Nix the ci lock pins (`docsNix`). The sandbox has no
# network, so every node of the ROOT flake.lock is fetched here, by the outer evaluator, and
# rewritten as a `path` node at its narHash: the inner evaluation reads the same inputs at the
# same hashes, offline. This is the construction gen-harness's `checks.tests-error` uses for a
# declarer's ci lock (`error-plane-check.nix`, "THE RE-PIN").
{
  pkgs,
  lib,
  src,
  docsNix,
}:
let
  lock = builtins.fromJSON (builtins.readFile "${src}/flake.lock");
  repin =
    n: node:
    if n == lock.root then
      node
    else
      node
      // {
        locked = {
          type = "path";
          path = (builtins.fetchTree node.locked).outPath;
          inherit (node.locked) narHash;
        }
        // lib.optionalAttrs (node.locked ? dir) { inherit (node.locked) dir; };
      };
  lockJson = builtins.toJSON (lock // { nodes = builtins.mapAttrs repin lock.nodes; });

  planted =
    case:
    pkgs.runCommand "docs-examples-${case}"
      {
        nativeBuildInputs = [
          pkgs.git
          pkgs.python3
          pkgs.diffutils
          pkgs.gnused
          pkgs.gnugrep
        ];
        inherit lockJson;
        passAsFile = [ "lockJson" ];
      }
      ''
        export HOME=$TMPDIR NIX_STATE_DIR=$TMPDIR/state NIX_STORE_DIR=$TMPDIR/store NIX_LOG_DIR=$TMPDIR/log
        export NIX_CONF_DIR=$TMPDIR/conf XDG_CONFIG_HOME=$TMPDIR/xdg XDG_CACHE_HOME=$TMPDIR/cache
        mkdir -p "$NIX_CONF_DIR"
        printf 'experimental-features = nix-command flakes\nshow-trace = false\nnix-path =\n' > "$NIX_CONF_DIR/nix.conf"
        export DOCS_NIX=${docsNix}/bin/nix
        export DOCS_NIX_VERSION=${lib.escapeShellArg "nix (Nix) ${docsNix.version}"}
        cp -r ${src} "$TMPDIR/src"
        chmod -R u+w "$TMPDIR/src"
        cp "$lockJsonPath" "$TMPDIR/src/flake.lock"
        cd "$TMPDIR/src"
        rc=0
        bash ${./docs-examples-planted.sh} ${case} > "$TMPDIR/log" 2>&1 || rc=$?
        cat "$TMPDIR/log"
        [ "$rc" -eq 0 ] || exit "$rc"
        cp "$TMPDIR/log" "$out"
      '';
in
lib.genAttrs [ "transcript" "hub-lib" "unpinned" "prose" ] (case: planted case)
