# gate-check — the check derivation for a `{ gate, gateKeys, report }` oracle, in the shape the
# hub's other checks print: the report as JSON, then a failure line naming every gate key that is not
# `true`. `passthru` carries the oracle and any extra values, so `nix eval './ci#checks.<system>.<name>.report'`
# reads the report without building.
{ pkgs, lib }:
{
  name,
  banner,
  oracle,
  passthru ? { },
}:
let
  failed = builtins.filter (k: oracle.gate.${k} != true) oracle.gateKeys;
  report = builtins.toJSON (
    {
      allOk = failed == [ ];
      inherit failed;
    }
    // oracle.report
  );
in
pkgs.runCommand name
  {
    inherit report;
    passAsFile = [ "report" ];
    passthru = passthru // {
      inherit (oracle) gate gateKeys report;
    };
  }
  ''
    echo "── ${name} ──"
    cat "$reportPath"
    echo
    ${lib.optionalString (failed != [ ]) ''
      echo ${lib.escapeShellArg "${banner}: ${lib.concatStringsSep " " failed}"} >&2
      exit 1
    ''}
    cp "$reportPath" "$out"
  ''
