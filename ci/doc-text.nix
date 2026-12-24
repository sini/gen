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

  # The tables of a markdown section, read as GFM reads them. A table opens at a delimiter row
  # (`| --- | :-: |`, leading and trailing pipe optional) directly under a header line that holds a
  # `|`, and runs over every following line up to the first blank line. A line may sit up to three
  # spaces in and may drop its leading pipe; each body line comes back with both normalised away
  # (`| ` restored), so a row reader sees one shape. Lines inside a fenced code block (``` or ~~~) or
  # inside a multi-line MDX (`{/* … */}`) or HTML (`<!-- … -->`) comment are never rows: they do not
  # render as table cells.
  #
  # `rows` are the body lines of every table, header and delimiter excluded, normalised; `raw` the same
  # lines as written, in the same order. `strays` are lines that
  # open with `|` outside any table: they render as paragraph text rather than as a row, so a reader
  # that counts rows reports them instead of dropping them.
  tables =
    body:
    let
      strip =
        l:
        let
          m = builtins.match " *(.*)" l;
        in
        if m == null then l else builtins.head m;
      normal = l: if lib.hasPrefix "|" (strip l) then strip l else "| " + strip l;
      isBlank = l: builtins.match " *" l != null;
      fenceOf =
        l:
        let
          m = builtins.match " {0,3}(`{3,}|~{3,}).*" l;
        in
        if m == null then null else builtins.substring 0 1 (builtins.head m);
      closesFence = c: l: builtins.match " {0,3}(${if c == "`" then "`{3,}" else "~{3,}"}) *" l != null;
      opensComment =
        l:
        if lib.hasInfix "{/*" l && !(lib.hasInfix "*/}" l) then
          "*/}"
        else if lib.hasInfix "<!--" l && !(lib.hasInfix "-->" l) then
          "-->"
        else
          null;
      isDelimiter =
        l: lib.hasInfix "|" l && builtins.match " {0,3}[|]? *:?-+:? *([|] *:?-+:? *)*[|]? *" l != null;
      step =
        acc: l:
        if acc.fence != null then
          acc // { fence = if closesFence acc.fence l then null else acc.fence; }
        else if acc.comment != null then
          acc // { comment = if lib.hasInfix acc.comment l then null else acc.comment; }
        else if fenceOf l != null then
          acc
          // {
            fence = fenceOf l;
            inTable = false;
            prev = null;
          }
        else if opensComment l != null then
          acc
          // {
            comment = opensComment l;
            inTable = false;
            prev = null;
          }
        else if isBlank l then
          acc
          // {
            inTable = false;
            prev = null;
          }
        else if acc.inTable then
          acc
          // {
            rows = acc.rows ++ [ (normal l) ];
            raw = acc.raw ++ [ l ];
          }
        else if acc.prev != null && lib.hasInfix "|" acc.prev && isDelimiter l then
          acc
          // {
            inTable = true;
            tableCount = acc.tableCount + 1;
            # the header was taken for a stray when it was read; it is a header
            strays =
              if acc.strays != [ ] && lib.last acc.strays == acc.prev then lib.init acc.strays else acc.strays;
            prev = null;
          }
        else
          acc
          // {
            strays = acc.strays ++ lib.optional (lib.hasPrefix "|" (strip l)) l;
            prev = l;
          };
      r = builtins.foldl' step {
        fence = null;
        comment = null;
        inTable = false;
        prev = null;
        rows = [ ];
        raw = [ ];
        strays = [ ];
        tableCount = 0;
      } body;
    in
    {
      inherit (r)
        rows
        raw
        strays
        tableCount
        ;
    };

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
