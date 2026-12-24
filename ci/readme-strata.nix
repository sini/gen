# readme-strata — README.md's "strata, one declaration" section must say what the roster declares.
#
# The section restates `gen.lib.roster.strata` three ways: the fenced listing of each published
# path with its members, the parenthetical member list after a stratum name ("`framework` (gen-…)"),
# and the counts ("Four strata", "Four of the five values publish", "it is **empty today**"). Each
# is read back out of the committed file and compared with `ci/roster-strata.nix`, the grouping the
# roster declares. A failing key names the restatement; the report carries both readings.
#
# ARMING. The `arming-*` keys run the same verdict over seeded worlds on every evaluation — a
# member renamed, a member moved to the wrong stratum, gen-vars added, the heading count changed —
# on the README text and on the declaration, and each must refuse. Every text seed also asserts that
# it changed the text, so a seed that stopped matching reads red rather than as a passing arm.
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
  doc = builtins.readFile ../README.md;

  # ── the reading: what the section says ──
  readingOf =
    doc:
    let
      sec = text.section "### ([A-Za-z]+) strata, one declaration" "#{1,3} .*" doc;
      flat = text.flatten (lib.concatStringsSep "\n" sec.body);
      fenceLines = lib.filter (l: builtins.match "gen\\.lib\\.([a-z]+) +([a-z ]+)" l != null) sec.body;
      fence = map (
        l:
        let
          m = builtins.match "gen\\.lib\\.([a-z]+) +([a-z ]+)" l;
        in
        {
          stratum = builtins.elemAt m 0;
          members = sort (lib.filter (w: w != "") (lib.splitString " " (builtins.elemAt m 1)));
        }
      ) fenceLines;
      parentheticals = map (m: {
        stratum = builtins.elemAt m 0;
        members = sort (map (lib.removePrefix "gen-") (lib.splitString ", " (builtins.elemAt m 1)));
      }) (spans "`([a-z]+)` \\((gen-[a-z]+(, gen-[a-z]+)*)\\)" flat);
      headingWord =
        if sec.found then builtins.head (builtins.match "### ([A-Za-z]+) strata.*" sec.head) else null;
      valuesSpans = spans "([A-Za-z]+) of the ([a-z]+) values publish" flat;
      valuesWords = if valuesSpans == [ ] then null else builtins.head valuesSpans;
    in
    {
      inherit (sec) found head;
      inherit fenceLines fence parentheticals;
      headingCount = if headingWord == null then null else text.numberWord headingWord;
      valuesCount =
        if valuesWords == null then
          null
        else
          map text.numberWord [
            (builtins.elemAt valuesWords 0)
            (builtins.elemAt valuesWords 1)
          ];
      saysRetiringEmpty = builtins.match ".*it is \\*\\*empty today\\*\\*.*" flat != null;
    };

  # ── the verdict: does a reading agree with a declaration ──
  verdictOf =
    s1: r:
    let
      expectedFence = map (g: {
        inherit (g) stratum members;
      }) s1.published;
      groupOf = s: lib.findFirst (g: g.stratum == s) null s1.groups;
      retiringEmpty = (groupOf "retiring").members == [ ];
    in
    {
      section-found = r.found;
      fence-agrees = r.fence == expectedFence;
      parenthetical-agrees = builtins.all (
        p: groupOf p.stratum != null && p.members == (groupOf p.stratum).members
      ) r.parentheticals;
      heading-count-agrees = r.headingCount == builtins.length s1.published;
      values-count-agrees =
        r.valuesCount == [
          (builtins.length s1.published)
          (builtins.length s1.order)
        ];
      retiring-claim-agrees = r.saysRetiringEmpty == retiringEmpty;
      strata-ordered = s1.unordered == [ ];
      every-rule-reaches =
        r.fence != [ ] && r.parentheticals != [ ] && r.headingCount != null && r.valuesCount != null;
    };

  reading = readingOf doc;
  verdict = verdictOf live reading;

  # ── arming: seeded worlds, each of which must refuse ──
  lineOf = s: lib.findFirst (l: lib.hasPrefix "gen.lib.${s} " l) null reading.fenceLines;
  edit =
    from: to: s:
    builtins.replaceStrings [ from ] [ to ] s;
  # A text seed: the edited document must differ from the shipped one AND the named key must refuse.
  textSeed =
    key: doc':
    let
      changed = lineOf "modules" != null && lineOf "substrate" != null && doc' != doc;
    in
    {
      inherit changed;
      refused = changed && (verdictOf live (readingOf doc')).${key} == false;
    };
  firstOf =
    s: builtins.head (lib.findFirst (g: g.stratum == s) { members = [ "" ]; } live.groups).members;
  moved = firstOf "modules";
  seeds = {
    # a member renamed in the listing
    rename-member = textSeed "fence-agrees" (
      edit (toString (lineOf "modules")) (edit " ${moved}" " ${moved}x" (toString (lineOf "modules"))) doc
    );
    # a member listed under the wrong stratum: dropped from its own line, added to substrate's
    wrong-stratum = textSeed "fence-agrees" (
      edit (toString (lineOf "substrate")) "${toString (lineOf "substrate")} ${moved}" (
        edit (toString (lineOf "modules")) (edit " ${moved}" "" (toString (lineOf "modules"))) doc
      )
    );
    # gen-vars added to the listing, and separately to the parenthetical
    add-gen-vars = textSeed "fence-agrees" (
      edit (toString (lineOf "substrate")) "${toString (lineOf "substrate")} vars" doc
    );
    add-gen-vars-parenthetical = textSeed "parenthetical-agrees" (edit "(gen-" "(gen-vars, gen-" doc);
    # the heading's count
    heading-count = textSeed "heading-count-agrees" (
      edit (toString reading.head) "### Eleven strata, one declaration" doc
    );
  };
  # Declaration seeds: the README unchanged, the roster moved under it.
  declSeeds = {
    member-moved-in-roster =
      !(verdictOf (s1Of (live.strata // { ${moved} = "substrate"; })) reading).fence-agrees;
    member-retiring-in-roster =
      !(verdictOf (s1Of (live.strata // { ${moved} = "retiring"; })) reading).retiring-claim-agrees;
    # the flake stops publishing a bucket the README still lists
    bucket-unpublished =
      !(verdictOf (import ./roster-strata.nix {
        gen = gen // {
          lib = builtins.removeAttrs gen.lib [ (lib.last (map (g: g.stratum) live.published)) ];
        };
      }) reading).fence-agrees;
    stratum-unordered =
      !(verdictOf (s1Of (live.strata // { ${moved} = "elsewhere"; })) reading).strata-ordered;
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
      expected = {
        fence = map (g: { inherit (g) stratum members; }) live.published;
        publishedCount = builtins.length live.published;
        valueCount = builtins.length live.order;
        retiring = (lib.findFirst (g: g.stratum == "retiring") null live.groups).members;
        inherit (live) unordered;
      };
      read = {
        inherit (reading)
          found
          fence
          parentheticals
          headingCount
          valuesCount
          saysRetiringEmpty
          ;
      };
      arming = {
        text = seeds;
        declaration = declSeeds;
      };
    };
  };
in
import ./gate-check.nix { inherit pkgs lib; } {
  name = "readme-strata";
  banner = "README.md STRATA DRIFT — the strata section no longer says what gen.lib.roster.strata declares, or an arming seed stopped refusing; the report above carries both readings";
  inherit oracle;
  passthru.strata = live;
}
