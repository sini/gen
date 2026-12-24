# The docs-examples lane's planted failures: one check per failure the lane exists to catch,
# each a CONTROL arm and a PLANTED arm run in one build (`docs-examples-planted.sh` holds the
# arms). The control must pass and the planted arm must fail with its own message; either arm
# reading otherwise reds the check. A seed that leaves the tree unchanged reds too, because a
# planted arm that edits nothing would read as a working refusal.
#
# ★ IN THE BUILD SANDBOX, BY THE PINNED EVALUATOR. The checker runs as the app runs it, from a
# copy of this tree committed to a scratch git repository, against the hub at that commit and
# with `DOCS_NIX` set to the upstream Nix the ci lock pins (`docsNix`).
#
# ★ THE LOCK IS LEFT AS WRITTEN; ITS SOURCES ARE PRE-REGISTERED. The sandbox has no network and
# the inner evaluator runs on a store of its own, so every node of the ROOT flake.lock is fetched
# here, by the outer evaluator, and added to that store under its fixed-output path (`source` at
# the node's narHash) before the checker runs. Both hub input forms then resolve offline at the
# locked hashes: the flake form's locked github inputs are already valid paths, and the non-flake
# form's fixed-output fetch rule (`default.nix`, `fetch.locked`) returns a valid path without
# downloading. Rewriting the nodes as `path` nodes, as gen-harness's `checks.tests-error` does
# for a ci lock, serves the flake form only: `fetch.locked` refuses a `path` node by name.
{
  pkgs,
  lib,
  src,
  docsNix,
}:
let
  lock = builtins.fromJSON (builtins.readFile "${src}/flake.lock");
  sources = lib.mapAttrsToList (n: node: {
    inherit n;
    path = (builtins.fetchTree node.locked).outPath;
  }) (lib.filterAttrs (n: node: n != lock.root && node ? locked) lock.nodes);
  register = lib.concatMapStrings (s: ''
    echo "registered ${s.n}: $(nix store add --mode nar --name source ${s.path})"
  '') sources;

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
      }
      ''
        export HOME=$TMPDIR NIX_STATE_DIR=$TMPDIR/state NIX_STORE_DIR=$TMPDIR/store NIX_LOG_DIR=$TMPDIR/log
        export NIX_CONF_DIR=$TMPDIR/conf XDG_CONFIG_HOME=$TMPDIR/xdg XDG_CACHE_HOME=$TMPDIR/cache
        mkdir -p "$NIX_CONF_DIR"
        printf 'experimental-features = nix-command flakes\nshow-trace = false\nnix-path =\n' > "$NIX_CONF_DIR/nix.conf"
        export DOCS_NIX=${docsNix}/bin/nix
        export DOCS_NIX_VERSION=${lib.escapeShellArg "nix (Nix) ${docsNix.version}"}
        PATH="${docsNix}/bin:$PATH"
        ${register}
        cp -r ${src} "$TMPDIR/src"
        chmod -R u+w "$TMPDIR/src"
        cd "$TMPDIR/src"
        rc=0
        bash ${./docs-examples-planted.sh} ${case} > "$TMPDIR/log" 2>&1 || rc=$?
        cat "$TMPDIR/log"
        [ "$rc" -eq 0 ] || exit "$rc"
        cp "$TMPDIR/log" "$out"
      '';
in
lib.genAttrs [ "transcript" "hub-lib" "unpinned" "prose" ] (case: planted case)
