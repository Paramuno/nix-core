# Evaluation-only host for `nix flake check`; frozen keeps it out of colmena.
{
  system = "x86_64-linux";
  user = "tester";
  frozen = true;
}
