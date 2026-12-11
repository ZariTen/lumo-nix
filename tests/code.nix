{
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
  test "$(${lumo-code}/bin/lumo --version)" = "lumo ${lumo-code.version}"
  ${lumo-code}/bin/lumo --help | grep -F 'Lumo Code:'
  ${
    if lumo == null then
      ""
    else
      ''
        test -x ${combined}/bin/lumo-desktop
        test "$(readlink -f ${combined}/bin/lumo)" = "$(readlink -f ${lumo-code}/bin/lumo)"
      ''
  }
  touch "$out"
''
