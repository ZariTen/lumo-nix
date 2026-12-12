#!/usr/bin/env bash
# Run with: nix develop --command bash tests/smoke.sh
set -euo pipefail

package="${1:-$(nix build .#lumo --no-link --print-out-paths)}"
artifacts="${2:-$(mktemp -d -t lumo-smoke.XXXXXXXX)}"
mkdir -p "$artifacts"
artifacts="$(realpath "$artifacts")"
profile="$(mktemp -d -t lumo-profile.XXXXXXXX)"
mkdir -m 700 "$profile/run" "$profile/cache" "$profile/cache/fontconfig"
trap 'rm -rf "$profile"' EXIT

# Use a private display, D-Bus session and profile; never touch a real login.
unset WAYLAND_DISPLAY WAYLAND_SOCKET
HOME="$profile" \
XDG_CONFIG_HOME="$profile/config" \
XDG_CACHE_HOME="$profile/cache" \
XDG_DATA_HOME="$profile/data" \
XDG_STATE_HOME="$profile/state" \
XDG_RUNTIME_DIR="$profile/run" \
XDG_CURRENT_DESKTOP="" \
GDK_BACKEND=x11 \
LIBGL_ALWAYS_SOFTWARE=1 \
xvfb-run -a -s '-screen 0 1280x900x24 -nolisten tcp' \
  dbus-run-session -- bash -euo pipefail -s -- "$package" "$artifacts" <<'EOF'
    "$1/bin/lumo-desktop" > "$2/startup.log" 2>&1 &
    pid=$!
    trap 'kill "$pid" 2>/dev/null || true; wait "$pid" 2>/dev/null || true' EXIT
    window=""
    for attempt in $(seq 1 30); do
      if ! kill -0 "$pid" 2>/dev/null; then
        cat "$2/startup.log" >&2
        echo "Lumo exited before opening a window" >&2
        exit 1
      fi
      window=$(xdotool search --onlyvisible --name "[Ll]umo" 2>/dev/null || true)
      if [ -n "$window" ]; then break; fi
      sleep 1
    done
    test -n "$window" || { cat "$2/startup.log" >&2; echo "No Lumo window" >&2; exit 1; }
    read -r window <<< "$window"
    xdotool getwindowname "$window"
    # Ignore decorations: a mapped window can have a completely blank WebKit view.
    # Require two nonblank frames so an initial paint alone cannot pass.
    rendered=0
    for attempt in $(seq 1 20); do
      sleep 1
      kill -0 "$pid"
      magick import -window "$window" "$2/window.png"
      if [[ $(magick "$2/window.png" -gravity center -crop 50%x50%+0+0 \
        -colorspace gray -format "%[fx:standard_deviation>0.02]" info:) == 1 ]]; then
        if (( rendered )); then
          echo "PASS: Lumo rendered; screenshot: $2/window.png"
          exit 0
        fi
        rendered=1
      else
        rendered=0
      fi
    done
    cat "$2/startup.log" >&2
    echo "Lumo window stayed blank; screenshot: $2/window.png" >&2
    exit 1
EOF
