{
  description = "MESS — Multi-repository Environment Synchronization System";
  inputs.nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";

  outputs =
    { nixpkgs, ... }:
    let
      eachSystem = f: nixpkgs.lib.genAttrs [ "x86_64-linux" "aarch64-linux" ] (
        system: f nixpkgs.legacyPackages.${system}
      );
    in
    {
      packages = eachSystem (pkgs: {
        default = pkgs.ocamlPackages.buildDunePackage {
          pname = "mess";
          version = "0.1.0";
          src = ./.;
          meta.mainProgram = "mess";
        };
      });

      devShells = eachSystem (pkgs: {
        default = pkgs.mkShell {
          packages = [ pkgs.ocaml pkgs.dune_3 pkgs.reuse ];
        };
      });
    };
}
