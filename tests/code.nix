{
  lib,
  runCommand,
  buildEnv,
  lumo-code,
  lumo ? null,
}:

let
  combined = buildEnv {
    name = "lumo-desktop-and-code";
    paths = [
      lumo
      lumo-code
    ];
  };
in
runCommand "lumo-code-test" { } ''
  export HOME="$TMPDIR/home"
  mkdir -p "$HOME"
  version="$(${lumo-code}/bin/lumo --version)"
  test "$version" = "lumo ${lumo-code.version}"
  ${lumo-code}/bin/lumo --help > help.txt
  grep -F 'Usage: lumo' help.txt
  ${lib.optionalString (lumo != null) ''
    test ${combined}/bin/lumo-desktop -ef ${lumo}/bin/lumo-desktop
    test ${combined}/bin/lumo -ef ${lumo-code}/bin/lumo
  ''}
  touch "$out"
''
