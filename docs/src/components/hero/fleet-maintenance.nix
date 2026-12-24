# The fleet the homepage hero draws, queries and changes: the changed version.
#
# Every label, query and answer the hero shows comes from this file and from
# fleet-maintenance.nix, through ./regen.py, which writes the outputs to ./out/.
# fleet-maintenance.nix is this file with one declaration changed, `maintenance`;
# regen.py refuses the pair if they differ anywhere else. Re-run it after any
# change here; the site build refuses a hero whose text is not in these files.
let
  gen = import (builtins.fetchGit "https://github.com/sini/gen") { };
  inherit (builtins)
    attrNames
    attrValues
    concatLists
    concatMap
    elem
    filter
    head
    listToAttrs
    match
    ;

  # Declarations.
  dependsOn = {
    lb = [ "api" ];
    api = [
      "db"
      "cache"
      "queue"
    ];
    worker = [ "queue" ];
  };
  regions = {
    us-east = "prod";
    eu-west = "prod";
    us-west = "staging";
  };
  hosts.us-east = [
    "lb-1"
    "api-1"
    "db-1"
    "cache-1"
    "queue-1"
    "worker-1"
  ];
  hosts.eu-west = [
    "lb-2"
    "api-2"
    "db-2"
    "cache-2"
  ];
  hosts.us-west = [
    "api-3"
    "db-3"
  ];
  replicaOf = {
    db-2 = [ "db-1" ];
  };
  maintenance = [ "db-1" ];

  # A host's role is its name before the dash; its region is the list it is in.
  role = h: head (match "([a-z]+)-[0-9]+" h);
  region = h: head (filter (r: elem h hosts.${r}) (attrNames hosts));
  allHosts = concatLists (attrValues hosts);
  services = attrNames (
    listToAttrs (
      map (s: {
        name = s;
        value = null;
      }) (attrNames dependsOn ++ concatLists (attrValues dependsOn))
    )
  );
  envs = attrNames (
    listToAttrs (
      map (e: {
        name = e;
        value = null;
      }) (attrValues regions)
    )
  );

  register = {
    service = listToAttrs (
      map (s: {
        name = s;
        value = { };
      }) services
    );
    env = listToAttrs (
      map (e: {
        name = e;
        value = { };
      }) envs
    );
    region = builtins.mapAttrs (_: _: { }) regions;
    host = listToAttrs (
      map (h: {
        name = h;
        value = {
          role = role h;
        };
      }) allHosts
    );
  };

  # Containment is the `in` edge: a host is in its region, a region in its environment.
  relations = {
    inherit dependsOn replicaOf;
    "in" =
      listToAttrs (
        map (h: {
          name = h;
          value = [ (region h) ];
        }) allHosts
      )
      // builtins.mapAttrs (_: e: [ e ]) regions;
  };

  fact = label: a: b: {
    head = "${label}:${a}:${b}";
    relata = [
      a
      b
    ];
  };
  atom = a: b: head: pos: neg: {
    inherit head pos neg;
    relata = [
      a
      b
    ];
  };
  edge = label: a: b: pos: neg: {
    head = "${label}:${a}:${b}";
    inherit label pos neg;
    relata = [
      a
      b
    ];
  };

  # Rules. A host needs a host of a service its own depends on, in its own region; it reaches
  # what it needs unless that host is in maintenance; and it fails over to a replica of a
  # primary it needs that is in maintenance.
  needs =
    a: b:
    atom a b "needs:${a}:${b}"
      [ "dependsOn:${role a}:${role b}" "in:${a}:${region a}" "in:${b}:${region a}" ]
      [ ];
  reaches = a: b: edge "reaches" a b [ "needs:${a}:${b}" ] [ "maintenance:${b}" ];
  failover =
    a: r: p:
    edge "reaches" a r
      [ "needs:${a}:${p}" "maintenance:${p}" "replicaOf:${r}:${p}" ]
      [ "maintenance:${r}" ];

  # The rules are grounded for every pair of hosts whose services are declared dependent, and
  # for every replica of a primary such a host depends on.
  pairs = concatMap (
    a: map (b: { inherit a b; }) (filter (b: elem (role b) (dependsOn.${role a} or [ ])) allHosts)
  ) allHosts;
  replicas = concatMap (r: map (p: { inherit r p; }) replicaOf.${r}) (attrNames replicaOf);

  declarations =
    concatMap (
      label: concatMap (a: map (b: fact label a b) relations.${label}.${a}) (attrNames relations.${label})
    ) (attrNames relations)
    ++ map (h: {
      head = "maintenance:${h}";
      relata = [ h ];
    }) maintenance
    ++ concatMap ({ a, b }: [
      (needs a b)
      (reaches a b)
    ]) pairs
    ++ concatMap (
      { r, p }: map ({ a, ... }: failover a r p) (filter ({ b, ... }: b == p) pairs)
    ) replicas;

  program = gen.program.program (services ++ envs ++ attrNames regions ++ allHosts) declarations;
  model = gen.program.model {
    inherit program;
    interpretation = [ ];
    prior = null;
    complete = true;
  };
in
gen.inspect.mkInspector {
  inherit
    register
    relations
    declarations
    model
    ;
  minted = {
    nodes = { };
    edges = [ ];
  };
}
