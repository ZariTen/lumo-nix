{
  description = "Lumo Desktop and Lumo Code for NixOS, packaged from official Proton releases";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs =
    { self, nixpkgs, ... }:
    let
      inherit (nixpkgs) lib;
      desktopSystem = "x86_64-linux";
      codeSystems = [
        "x86_64-linux"
        "aarch64-linux"
      ];
      desktopPkgs = import nixpkgs {
        system = desktopSystem;
        # Permission applies only to this binary, not all unfree software.
        config.allowUnfreePredicate = pkg: lib.getName pkg == "lumo";
      };
      lumo = desktopPkgs.callPackage ./package.nix { };
      desktopApp = mkApp lumo;
      mkApp = package: {
        type = "app";
        program = "${package}/bin/${package.meta.mainProgram}";
        meta.description = package.meta.description;
      };
      forCodeSystems = f: lib.genAttrs codeSystems (system: f system nixpkgs.legacyPackages.${system});
      code = forCodeSystems (_: pkgs: pkgs.callPackage ./code.nix { });
    in
    {
      packages = forCodeSystems (
        system: _:
        {
          lumo-code = code.${system};
        }
        // lib.optionalAttrs (system == desktopSystem) {
          inherit lumo;
          default = lumo;
        }
      );

      apps = forCodeSystems (
        system: _:
        {
          lumo-code = mkApp code.${system};
        }
        // lib.optionalAttrs (system == desktopSystem) {
          lumo = desktopApp;
          default = desktopApp;
        }
      );

      overlays.default =
        final: prev:
        {
          lumo = final.callPackage ./package.nix { };
        }
        // lib.optionalAttrs (lib.elem prev.stdenv.hostPlatform.system codeSystems) {
          lumo-code = final.callPackage ./code.nix { };
        };

      devShells.${desktopSystem}.default = desktopPkgs.mkShellNoCC {
        packages = with desktopPkgs; [
          xvfb-run
          xdotool
          imagemagick
          dbus
        ];
      };

      checks = forCodeSystems (
        system: pkgs:
        {
          lumo-code =
            assert (pkgs.extend self.overlays.default).lumo-code.drvPath == code.${system}.drvPath;
            pkgs.callPackage ./tests/code.nix {
              lumo-code = code.${system};
              lumo = if system == desktopSystem then lumo else null;
            };
          updater-code = pkgs.runCommand "lumo-code-updater-tests" { nativeBuildInputs = [ pkgs.nodejs ]; } ''
            mkdir -p scripts tests
            cp ${./code.nix} code.nix
            cp ${./scripts/update-lumo-code.mjs} scripts/update-lumo-code.mjs
            cp ${./tests/update-lumo-code.test.mjs} tests/update-lumo-code.test.mjs
            node --test tests/update-lumo-code.test.mjs
            touch "$out"
          '';
        }
        // lib.optionalAttrs (system == desktopSystem) {
          package = desktopPkgs.callPackage ./tests/package.nix { inherit lumo; };
          updater = pkgs.runCommand "lumo-updater-tests" { nativeBuildInputs = [ pkgs.nodejs ]; } ''
            mkdir -p scripts tests
            cp ${./scripts/update-lumo.mjs} scripts/update-lumo.mjs
            cp ${./tests/update-lumo.test.mjs} tests/update-lumo.test.mjs
            node --test tests/update-lumo.test.mjs
            touch "$out"
          '';
        }
      );
      formatter.${desktopSystem} = desktopPkgs.nixfmt;
    };
}
