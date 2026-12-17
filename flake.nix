{
  description = "MESS — Multi-repository Environment Synchronization System";
  inputs.nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";

  outputs =
    { nixpkgs, self }:
    let
      eachSystem = f: nixpkgs.lib.genAttrs [ "x86_64-linux" "aarch64-linux" ] (
        system: f nixpkgs.legacyPackages.${system}
      );
      tools = pkgs: with pkgs; [ ocaml dune_3 gnumake git python3 ocamlformat reuse ];
    in
    {
      packages = eachSystem (pkgs: {
        default = pkgs.ocamlPackages.buildDunePackage {
          pname = "mess";
          version = "0.2.0";
          src = ./.;
          doCheck = true;
          nativeCheckInputs = [ pkgs.git pkgs.python3 ];
          nativeBuildInputs = [ pkgs.makeWrapper ];
          postFixup = ''
            wrapProgram "$out/bin/mess" --suffix PATH : ${pkgs.git}/bin
          '';
          meta.mainProgram = "mess";
        };
      });

      checks = eachSystem (pkgs: {
        package = self.packages.${pkgs.stdenv.hostPlatform.system}.default;
        quality = pkgs.runCommand "mess-quality" { nativeBuildInputs = tools pkgs; } ''
          cp -r ${./.} source
          chmod -R u+w source
          cd source
          make lint
          make fmt-check
          touch "$out"
        '';
      });

      devShells = eachSystem (pkgs: {
        default = pkgs.mkShell { packages = tools pkgs; };
      });
    };
}
