# catalogue-roster — the two library catalogues must list exactly the roster.
#
# The hub README's library tables ("What it provides") and the docs catalogue
# (docs/src/content/docs/reference/libraries.mdx, "Library catalogue") each carry one row per roster
# member. Both are hand-written, so a member that joins, leaves or is renamed on the roster leaves a
# stale row behind. This reads each table's rows, repeats kept, and compares them with
# `ci/roster-strata.nix`'s members, read from `gen.lib.roster.strata`: every member exactly once
# across a document's tables, none missing, none unknown, none twice. gen-vars is named outright:
# it is not a roster library (ADR-0003), so a row for it is reported by name as well as counted as
# extra. The catalogue's own count sentences ("all N Gen libraries", "Browse the N libraries")
# must equal the roster size.
#
# Tables are read as GFM renders them (`ci/doc-text.nix` `tables`): a header, a delimiter row, then
# every line up to the first blank one, leading pipe optional and up to three spaces of indent; a line
# in a code block or a multi-line comment is never a row. Every body line must parse as a row, and a
# `|` line outside every table is reported with them, so a malformed row is named in `unparsed`
# rather than dropping out of the comparison as an absence.
#
# ARMING, as in `ci/readme-strata.nix`: the `arming-*` keys run the verdict over seeded documents
# (a member renamed, a row dropped or listed twice, gen-vars added with and without its leading pipe
# or indented, a malformed row, a row moved into a code block or a comment, a wrong count) and a
# seeded roster, every evaluation; each must refuse, and every text seed must change the text.
{
  gen,
  lib,
  pkgs,
}:
let
  text = import ./doc-text.nix { inherit lib; };
  inherit (text) sort spans;
  # S1 over a seeded declaration: the flake's own `lib`, with `roster.strata` replaced.
  s1Of =
    strata:
    import ./roster-strata.nix {
      gen = gen // {
        lib = gen.lib // {
          roster = { inherit strata; };
        };
      };
    };
  live = import ./roster-strata.nix { inherit gen; };
  readme = builtins.readFile ../README.md;
  catalogue = builtins.readFile ../docs/src/content/docs/reference/libraries.mdx;

  # Not roster libraries, named so a row for one is reported by name (ADR-0003 for gen-vars).
  excluded = [ "gen-vars" ];

  # POSIX ERE: a literal bracket is a one-member bracket expression (`[[]`, `[]]`); `\\]` is refused.
  # A row reaches these normalised by `doc-text.tables` (indent stripped, leading `| ` restored);
  # cell padding is free, as it renders the same.
  readmeRowRe = "\\| *[[](gen-[a-z]+)[]]\\(https://github\\.com/sini/([A-Za-z0-9_.-]+)\\) *\\|.*";
  catalogueRowRe = "\\| *(gen-[a-z]+) *\\|.*";

  readingOf =
    {
      startRe,
      rowRe,
      doc,
    }:
    let
      sec = text.section startRe "## .*" doc;
      t = text.tables sec.body;
      lines = t.rows;
      parsed = map (l: {
        line = l;
        m = builtins.match rowRe l;
      }) lines;
      rows = lib.filter (p: p.m != null) parsed;
      names = map (p: builtins.elemAt p.m 0) rows;
    in
    {
      inherit (sec) found;
      inherit lines;
      inherit (t) tableCount raw;
      names = sort names;
      # a table line that is not a row, and a `|` line outside every table, are both named
      unparsed = map (p: p.line) (lib.filter (p: p.m == null) parsed) ++ t.strays;
      # README rows link a repository; the link must name the row's own library.
      linkMismatch = map (p: p.line) (
        lib.filter (p: builtins.length p.m > 1 && builtins.elemAt p.m 0 != builtins.elemAt p.m 1) rows
      );
    };

  readmeReading =
    doc:
    readingOf {
      startRe = "## What it provides";
      rowRe = readmeRowRe;
      inherit doc;
    };
  catalogueReading =
    doc:
    readingOf {
      startRe = "## Library catalogue";
      rowRe = catalogueRowRe;
      inherit doc;
    };

  figuresOf =
    doc:
    let
      flat = text.flatten doc;
      read = re: map (s: lib.toInt (builtins.head s)) (spans re flat);
    in
    {
      all = read "all ([0-9]+) Gen libraries";
      browse = read "Browse the ([0-9]+) libraries";
    };

  duplicatesOf = names: lib.unique (lib.filter (n: lib.count (x: x == n) names > 1) names);

  verdictOf =
    s1: rm: cat: fig:
    let
      n = builtins.length s1.repos;
    in
    {
      readme-section-found = rm.found;
      # `names` is sorted with repeats kept, so `==` compares multisets: a row listed twice already
      # fails `*-rows-agree`. `*-rows-unique` names that case on its own.
      readme-rows-agree = rm.names == s1.repos;
      readme-rows-unique = duplicatesOf rm.names == [ ];
      readme-rows-parse = rm.unparsed == [ ] && rm.linkMismatch == [ ];
      catalogue-section-found = cat.found;
      catalogue-rows-agree = cat.names == s1.repos;
      catalogue-rows-unique = duplicatesOf cat.names == [ ];
      catalogue-rows-parse = cat.unparsed == [ ];
      excluded-absent = builtins.all (
        e: !(builtins.elem e rm.names) && !(builtins.elem e cat.names)
      ) excluded;
      catalogue-figures-agree = fig.all == [ n ] && fig.browse == [ n ];
    };

  rm = readmeReading readme;
  cat = catalogueReading catalogue;
  fig = figuresOf catalogue;
  verdict = verdictOf live rm cat fig;

  # ── arming ──
  edit =
    from: to: s:
    builtins.replaceStrings [ from ] [ to ] s;
  # seeds edit the document, so they anchor on rows as written, never on their normalised form
  firstLine = r: if r.raw == [ ] then "" else builtins.head r.raw;
  lastLine = r: if r.raw == [ ] then "" else lib.last r.raw;
  # The first row taken out of its table and re-set after the last row inside `open`…`close`
  # (a code block, a comment): it still reads in the source, and no longer renders as a row.
  moveOut =
    r: open: close: doc:
    edit "${lastLine r}\n" "${lastLine r}\n\n${open}\n${firstLine r}\n${close}\n" (
      edit "${firstLine r}\n" "" doc
    );
  firstName = if rm.names == [ ] then "" else builtins.head rm.names;
  # `doc'` must differ from `doc`, and key `key` of the verdict over the seeded pair must be false.
  seedReadme =
    key: doc':
    let
      changed = firstLine rm != "" && doc' != readme;
    in
    {
      inherit changed;
      refused = changed && (verdictOf live (readmeReading doc') cat fig).${key} == false;
    };
  seedCatalogue =
    key: doc':
    let
      changed = firstLine cat != "" && doc' != catalogue;
    in
    {
      inherit changed;
      refused = changed && (verdictOf live rm (catalogueReading doc') (figuresOf doc')).${key} == false;
    };
  renamed = "${firstName}x";
  seeds = {
    readme-rename-member = seedReadme "readme-rows-agree" (
      edit "[${firstName}](https://github.com/sini/${firstName})"
        "[${renamed}](https://github.com/sini/${renamed})"
        readme
    );
    readme-drop-row = seedReadme "readme-rows-agree" (edit "${firstLine rm}\n" "" readme);
    readme-duplicate-row = seedReadme "readme-rows-unique" (
      edit "${firstLine rm}\n" "${firstLine rm}\n${firstLine rm}\n" readme
    );
    readme-add-gen-vars = seedReadme "excluded-absent" (
      edit "${firstLine rm}\n"
        "${firstLine rm}\n| [gen-vars](https://github.com/sini/gen-vars) | seeded |\n"
        readme
    );
    readme-malformed-row = seedReadme "readme-rows-parse" (
      edit "${firstLine rm}\n" "${firstLine rm}\n| gen-vars seeded |\n" readme
    );
    readme-link-mismatch = seedReadme "readme-rows-parse" (
      edit "[${firstName}](https://github.com/sini/${firstName})"
        "[${firstName}](https://github.com/sini/${renamed})"
        readme
    );
    catalogue-rename-member = seedCatalogue "catalogue-rows-agree" (
      edit "| ${firstName} |" "| ${renamed} |" catalogue
    );
    catalogue-duplicate-row = seedCatalogue "catalogue-rows-unique" (
      edit "${firstLine cat}\n" "${firstLine cat}\n${firstLine cat}\n" catalogue
    );
    catalogue-add-gen-vars = seedCatalogue "excluded-absent" (
      edit "${firstLine cat}\n" "${firstLine cat}\n| gen-vars | seeded | seeded | None |\n" catalogue
    );
    catalogue-malformed-row = seedCatalogue "catalogue-rows-parse" (
      edit "${firstLine cat}\n" "${firstLine cat}\n| gen-vars seeded |\n" catalogue
    );
    # GFM table extent: a row without its leading pipe, and one indented, still render as rows
    catalogue-pipeless-row = seedCatalogue "excluded-absent" (
      edit "${lastLine cat}\n" "${lastLine cat}\ngen-vars | seeded | seeded | None\n" catalogue
    );
    catalogue-indented-row = seedCatalogue "excluded-absent" (
      edit "${lastLine cat}\n" "${lastLine cat}\n  | gen-vars | seeded | seeded | None |\n" catalogue
    );
    # a row in a code block or a comment no longer renders as one
    catalogue-row-in-code-block = seedCatalogue "catalogue-rows-agree" (
      moveOut cat "```text" "```" catalogue
    );
    catalogue-row-in-mdx-comment = seedCatalogue "catalogue-rows-agree" (
      moveOut cat "{/*" "*/}" catalogue
    );
    readme-row-in-code-block = seedReadme "readme-rows-agree" (moveOut rm "```text" "```" readme);
    catalogue-browse-figure = seedCatalogue "catalogue-figures-agree" (
      edit "Browse the ${toString (builtins.length live.repos)} libraries" "Browse the ${
        toString (builtins.length live.repos + 1)
      } libraries" catalogue
    );
    catalogue-figure = seedCatalogue "catalogue-figures-agree" (
      edit "all ${toString (builtins.length live.repos)} Gen libraries" "all ${
        toString (builtins.length live.repos + 1)
      } Gen libraries" catalogue
    );
  };
  # The documents unchanged, the roster moved under them: a new member with no row reds both tables.
  declSeeds = {
    member-joins-roster =
      let
        v = verdictOf (s1Of (live.strata // { seeded = "substrate"; })) rm cat fig;
      in
      !v.readme-rows-agree && !v.catalogue-rows-agree;
  };

  oracle = {
    gate =
      verdict
      // lib.mapAttrs' (k: v: lib.nameValuePair "arming-${k}" v.refused) seeds
      // lib.mapAttrs' (k: v: lib.nameValuePair "arming-${k}" v) declSeeds;
    gateKeys =
      builtins.attrNames verdict
      ++ map (k: "arming-${k}") (builtins.attrNames seeds)
      ++ map (k: "arming-${k}") (builtins.attrNames declSeeds);
    report = {
      rosterSize = builtins.length live.repos;
      roster = live.repos;
      inherit excluded;
      readme = {
        rowCount = builtins.length rm.names;
        inherit (rm) tableCount;
        missing = lib.filter (n: !(builtins.elem n rm.names)) live.repos;
        extra = lib.filter (n: !(builtins.elem n live.repos)) rm.names;
        duplicates = duplicatesOf rm.names;
        excludedPresent = lib.filter (e: builtins.elem e rm.names) excluded;
        inherit (rm) unparsed linkMismatch;
      };
      catalogue = {
        rowCount = builtins.length cat.names;
        inherit (cat) tableCount;
        missing = lib.filter (n: !(builtins.elem n cat.names)) live.repos;
        extra = lib.filter (n: !(builtins.elem n live.repos)) cat.names;
        duplicates = duplicatesOf cat.names;
        excludedPresent = lib.filter (e: builtins.elem e cat.names) excluded;
        inherit (cat) unparsed;
        figures = fig;
      };
      arming = {
        text = seeds;
        declaration = declSeeds;
      };
    };
  };
in
import ./gate-check.nix { inherit pkgs lib; } {
  name = "catalogue-roster";
  banner = "LIBRARY CATALOGUE DRIFT — README.md's library tables or the docs catalogue no longer list exactly the roster, or an arming seed stopped refusing; the report above names the missing, extra and unparsed rows";
  inherit oracle;
  passthru.strata = live;
}
