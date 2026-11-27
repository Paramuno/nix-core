{
  description = "nix-core: shared NixOS + Home Manager modules, consumed through lib.mkFlake";

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";
    # follows: reuse this nixpkgs instead of each input's own pin (one nixpkgs to fetch/evaluate)
    nur = {
      url = "github:nix-community/NUR";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    disko = {
      url = "github:nix-community/disko/latest"; # Declarative partition modification & mounting
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nix-flatpak.url = "github:gmodena/nix-flatpak/?ref=latest"; # flatpacks
    agenix = {
      url = "github:ryantm/agenix"; # agenix secrets colmena
      inputs.nixpkgs.follows = "nixpkgs";
    };
    colmena = {
      url = "github:zhaofengli/colmena"; # CLI + lib.makeHive from one source
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.stable.follows = "nixpkgs";
    };

    # Particular sources
    ags.url = "github:Aylur/ags/v1";
    zjstatus = {
      url = "github:dj95/zjstatus";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    inputs:
    let
      lib = import ./lib { inherit inputs; };
    in
    # Core checks itself through hosts/test, with no repo of its own on top
    lib.mkFlake {
      inputs = { };
      root = ./.;
      tailnet = "example.ts.net";
      hyprlandCheckHost = "test";
    }
    // {
      inherit lib;
    };
}
