# Evaluate the public one-service.nix declaration-to-delivery walkthrough
# directly against the Hub (`gen.merge`, `gen.aspects`, `gen.bind`, `gen.delivery`).
#
# Emits ONLY real evaluated values and real `gen-merge` provenance fields
# (`winners`, `priority`, `defs`) across two variants (default 8080 vs override 8443)
# and three delivery classes (`nixos`, `terranix`, `kubernetes`).
let
  repoRoot = ../..;
  gen = (builtins.getFlake "path:${toString repoRoot}").lib.roster;
  inherit (gen.merge)
    evalModuleTree
    mkOption
    mkDefault
    types
    ;

  cnf.keySemantics = {
    nixos.category = "class";
    terranix.category = "class";
    kubernetes.category = "class";
  };

  evalVariant =
    extraModules:
    let
      declared = evalModuleTree { } (
        [
          ((gen.aspects.mkAspectSchema cnf).mkAspectModule { })
          {
            options.api.port = mkOption { type = types.int; };
            options.services = mkOption {
              type = types.attrsOf types.raw;
              default = { };
            };
          }
          {
            _file = "/aspects/api.nix";
            aspects.api.nixos =
              { node, ... }:
              {
                services.nginx.virtualHosts.${node.name}.listen = [ { port = node.port; } ];
              };
            aspects.api.terranix =
              { node, ... }:
              {
                resource.aws_security_group_rule.${node.name} = {
                  from_port = node.port;
                  to_port = node.port;
                };
              };
            aspects.api.kubernetes =
              { node, ... }:
              {
                services.${node.name}.spec.ports = [ { port = node.port; } ];
              };
          }
          (
            { config, ... }:
            {
              _file = "/services/defaults.nix";
              api.port = mkDefault 8080;
              services.api = {
                name = "api";
                port = config.api.port;
                aspects = [ "api" ];
              };
            }
          )
        ]
        ++ extraModules
      );

      projected = gen.delivery.project { selectNodes = values: values.services; } cnf declared.config;

      toData =
        { modules, bindings, ... }:
        {
          moduleCount = builtins.length modules;
          boundNode = bindings.node;
          output =
            (evalModuleTree { } (
              [ { freeformType = types.lazyAttrsOf types.anything; } ]
              ++ map (module: (gen.bind.wrap { bindings.node = bindings.node; } module).module) modules
            )).config;
        };

      realized = gen.delivery.realize { } {
        nixos = toData;
        terranix = toData;
        kubernetes = toData;
      } projected;
    in
    {
      apiPort = declared.config.api.port;
      provenance = {
        inherit (declared.provenance.api.port) winners priority defs;
      };
      targets = builtins.mapAttrs (_cls: nodes: nodes.api) realized;
    };
in
{
  schema = "gen-delivery-walkthrough-v1";
  variants = {
    default = evalVariant [ ];
    override = evalVariant [
      {
        _file = "/services/tls-override.nix";
        api.port = 8443;
      }
    ];
  };
}
