# doc-text — the small text readers the roster-agreement checks share (`ci/readme-strata.nix`,
# `ci/catalogue-roster.nix`). Pure functions of a document string; no file is read here.
{ lib }:
rec {
  lines = doc: lib.splitString "\n" doc;

  # The lines strictly between the first line matching `startRe` and the next line matching `endRe`.
  # `found` is false when no line matches `startRe`, so an empty body is never mistaken for an empty
  # section. `head` is the matched start line.
  section =
    startRe: endRe: doc:
    let
      step =
        acc: l:
        if acc.state == "before" then
          if builtins.match startRe l != null then
            acc
            // {
              state = "in";
              head = l;
            }
          else
            acc
        else if acc.state == "in" then
          if builtins.match endRe l != null then
            acc // { state = "after"; }
          else
            acc // { body = acc.body ++ [ l ]; }
        else
          acc;
      r = builtins.foldl' step {
        state = "before";
        head = null;
        body = [ ];
      } (lines doc);
    in
    {
      found = r.state != "before";
      inherit (r) head body;
    };

  # Whitespace runs folded to one space, so a phrase reads the same wherever prose wraps.
  flatten =
    s:
    lib.concatStringsSep " " (
      lib.filter (w: w != "") (lib.splitString " " (lib.replaceStrings [ "\n" "\t" ] [ " " " " ] s))
    );

  # Every capture list of `re` over `s` (POSIX ERE; `builtins.split` returns the captures of each match).
  spans = re: s: lib.filter builtins.isList (builtins.split re s);

  # Table body rows of a markdown section: lines opening with `|`, minus the header row (`| Library`)
  # and the delimiter row (`| ---`, `|---`).
  tableRows =
    body:
    lib.filter (
      l:
      lib.hasPrefix "|" l
      && builtins.match "\\| *Library *\\|.*" l == null
      && builtins.match "\\| *:?-+.*" l == null
    ) body;

  sort = builtins.sort builtins.lessThan;

  # The spelled-out counts the prose uses, read case-insensitively. A word outside the table reads
  # null, which never equals a count.
  numberWord =
    w:
    let
      words = {
        one = 1;
        two = 2;
        three = 3;
        four = 4;
        five = 5;
        six = 6;
        seven = 7;
        eight = 8;
        nine = 9;
        ten = 10;
        eleven = 11;
        twelve = 12;
      };
    in
    words.${lib.toLower w} or null;
}
