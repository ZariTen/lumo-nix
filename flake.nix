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
      pkgsFor = lib.genAttrs codeSystems (
        system:
        import nixpkgs {
          inherit system;
          overlays = [ self.overlays.default ];
          config.allowUnfreePredicate = pkg: lib.getName pkg == "lumo";
        }
      );
      desktopPkgs = pkgsFor.${desktopSystem};
      mkApp = _: package: {
        type = "app";
        program = lib.getExe package;
        meta.description = package.meta.description;
      };
      updaterTest =
        pkgs: name: package:
        pkgs.runCommand "${name}-updater-tests" { nativeBuildInputs = [ pkgs.nodejs ]; } ''
          mkdir -p scripts tests
          cp ${package} ${baseNameOf package}
          cp ${./scripts + "/update-${name}.mjs"} scripts/update-${name}.mjs
          cp ${./tests + "/update-${name}.test.mjs"} tests/update-${name}.test.mjs
          node --test tests/update-${name}.test.mjs
          touch "$out"
        '';
    in
    {
      packages = lib.mapAttrs (
        system: pkgs:
        {
          inherit (pkgs) lumo-code;
        }
        // lib.optionalAttrs (system == desktopSystem) {
          inherit (pkgs) lumo;
          default = pkgs.lumo;
        }
      ) pkgsFor;

      apps = lib.mapAttrs (_: lib.mapAttrs mkApp) self.packages;

      overlays.default =
        final: prev:
        let
          system = prev.stdenv.hostPlatform.system;
        in
        lib.optionalAttrs (system == desktopSystem) {
          lumo = final.callPackage ./package.nix { };
        }
        // lib.optionalAttrs (lib.elem system codeSystems) {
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

      checks = lib.mapAttrs (
        system: pkgs:
        assert (self.overlays.default pkgs pkgs ? lumo) == (system == desktopSystem);
        {
          lumo-code =
            assert pkgs.lumo-code.drvPath == (pkgs.callPackage ./code.nix { }).drvPath;
            pkgs.callPackage ./tests/code.nix {
              lumo = if system == desktopSystem then pkgs.lumo else null;
            };
          updater-code = updaterTest pkgs "lumo-code" ./code.nix;
        }
        // lib.optionalAttrs (system == desktopSystem) {
          package = pkgs.callPackage ./tests/package.nix { };
          updater = updaterTest pkgs "lumo" ./package.nix;
        }
      ) pkgsFor;
      formatter.${desktopSystem} = desktopPkgs.nixfmt;
    };
}
