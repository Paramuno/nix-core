# `nsd`: deploy, status and rollback for both repos' hosts. Named nsd-deploy: nixpkgs' `nsd` is a DNS server.
# the HM module apps/nsd.nix sets `env` (which checkouts, how to reach the lab).
{
  writeShellApplication,
  colmena,
  curl,
  git,
  jq,
  env ? { },
}:
writeShellApplication {
  name = "nsd";
  runtimeInputs = [
    colmena
    curl
    git
    jq
  ];
  runtimeEnv = env;
  text = builtins.readFile ./nsd.sh;
}
