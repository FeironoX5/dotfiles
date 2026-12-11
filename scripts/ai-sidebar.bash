#!/usr/bin/env bash
# Mod+slash: MultiTool as a left-edge sidebar, 30% of the output, full height.
#
# MultiTool is launched *inside* windowtolayer (the HA-Desktop-Widget fork, see
# ~/.local/src/windowtolayer-ha), so its window is a real wlr-layer-shell
# surface on the `top` layer instead of a floating niri window. That buys:
#   - niri window bindings (mod+f and friends) never touch it;
#   - it lives on every workspace (a layer surface belongs to the output);
#   - hiding is exact: layer surfaces are not clamped like floating windows,
#     so a negative margin moves the surface fully off-screen — no pixels, no
#     input region, and the app keeps running with all its state.
#
# Two local patches on top of the fork (both are in the installed helper):
#   * `place <title> <x> <y>` accepts negative coordinates (upstream: 0..=32768);
#   * `place * <x> <y>` applies to every toplevel — MultiTool's title changes
#     with the chat, so matching by title is useless for a toggle.
#
# Flow:
#   hidden, app closed    -> launch under the helper, shown
#   hidden, app running   -> show
#   running outside helper-> relaunch inside it, shown  (a plain window cannot
#                            become a layer surface without a restart)
#   shown                 -> place * -<offscreen> 0
#
# No daemon, no systemd unit, no workspace parking.

set -uo pipefail
export PATH="${HOME}/.local/bin:/usr/local/bin:/usr/bin:/bin:${PATH:-}"

readonly APPIMAGE="${HOME}/AppImages/multitool-x64.AppImage"
readonly HELPER="${HOME}/.local/bin/windowtolayer-layer"
readonly NAMESPACE="multitool-sidebar"
readonly SOCKET_NAME="multitool-sidebar"
readonly WIDTH_RATIO=30
# The app draws its card inset by ~16 px from the surface's left edge (a shadow
# margin, same story as TOP_MARGIN). 13 + 16 puts the card at x=29, flush with
# waybar's last pixel and its 1 px border.
readonly LEFT_MARGIN=13
# MultiTool's own surface carries ~12 px of transparent padding above its card,
# so the surface is pulled up by that much to make the card start at the very
# top edge instead of 12 px lower.
readonly TOP_MARGIN=-12
readonly OFFSCREEN=-6000

# Opaque rectangle drawn behind the sidebar in the card's own colour, so the
# app's rounded corners and its transparent padding do not show wallpaper, and
# the 1-2 px seam against waybar disappears.
readonly BACKDROP="${HOME}/.local/bin/sidebar-backdrop"
readonly BACKDROP_COLOR="151515"
readonly BAR_EDGE=29
readonly BACKDROP_PID="${XDG_RUNTIME_DIR:-/tmp}/${SOCKET_NAME}.bg.pid"

readonly SOCKET="${XDG_RUNTIME_DIR:-/tmp}/${SOCKET_NAME}"
readonly CTL="${SOCKET}.ctl"
readonly READY="${SOCKET}.ready"
readonly STATE="${XDG_RUNTIME_DIR:-/tmp}/${SOCKET_NAME}.state"

NIRI_BIN="$(command -v lniri || command -v niri || true)"

die() {
    notify-send "MultiTool sidebar" "$*" 2>/dev/null || printf 'ai-sidebar: %s\n' "$*" >&2
    exit 1
}

niri() {
    "$NIRI_BIN" msg "$@" >/dev/null 2>&1 || true
}

# --- state ----------------------------------------------------------------

helper_pid() {
    [[ -f "$READY" ]] || return 1
    local pid
    pid="$(cat "$READY" 2>/dev/null)"
    [[ -n "$pid" ]] && kill -0 "$pid" 2>/dev/null && printf '%s' "$pid"
}

helper_alive() { [[ -n "$(helper_pid)" ]]; }

app_pid() {
    pgrep -f -- "$APPIMAGE" 2>/dev/null | head -1
}

mapped() {
    [[ -n "$NIRI_BIN" ]] || return 1
    "$NIRI_BIN" msg -j layers 2>/dev/null |
        jq -e --arg ns "$NAMESPACE" 'any(.[]; .namespace == $ns)' >/dev/null
}

get_state() {
    [[ "$(cat "$STATE" 2>/dev/null)" == "hidden" ]] && echo hidden || echo shown
}

set_state() { printf '%s\n' "$1" >"$STATE"; }

# --- helper control -------------------------------------------------------

# One line per connection on the control socket: `place <title|*> <x> <y>`,
# `raise`, `restore`, `outputs`. The helper splits fields on TABs, not spaces.
ctl() {
    python3 - "$CTL" "$1" <<'PY' 2>/dev/null
import socket, sys
path, line = sys.argv[1], sys.argv[2]
s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
s.settimeout(2)
try:
    s.connect(path)
    s.sendall(line.replace(" ", "\t").encode() + b"\n")
finally:
    s.close()
PY
}

# --- geometry -------------------------------------------------------------

output_geometry() {
    local name
    name="$("$NIRI_BIN" msg -j workspaces 2>/dev/null |
        jq -r 'first(.[] | select(.is_focused)) | .output // empty')"
    "$NIRI_BIN" msg -j outputs 2>/dev/null |
        jq -r --arg name "$name" '
            (if $name != "" then .[$name] else (to_entries[0].value) end)
            | .logical
            | "\(.width) \(.height)"'
}

sidebar_size() {
    local geometry width height
    geometry="$(output_geometry)"
    width="${geometry%% *}"
    height="${geometry##* }"
    [[ "$width" =~ ^[0-9]+$ && "$height" =~ ^[0-9]+$ ]] || return 1
    printf '%sx%s' \
        "$(awk -v w="$width" -v r="$WIDTH_RATIO" 'BEGIN { printf "%d", (w*r/100)+0.5 }')" \
        "$height"
}

# --- backdrop -------------------------------------------------------------

# The script may run from inside MultiTool, where WAYLAND_DISPLAY points at the
# helper's own socket; the backdrop needs the real compositor socket.
compositor_display() {
    local d="${WAYLAND_DISPLAY:-}" s
    if [[ -n "$d" && "$d" != "$SOCKET_NAME" ]]; then
        printf '%s' "$d"
        return 0
    fi
    for s in "${XDG_RUNTIME_DIR:-/tmp}"/wayland-[0-9]*; do
        [[ -S "$s" ]] && { printf '%s' "${s##*/}"; return 0; }
    done
    return 1
}

backdrop_pid() {
    [[ -f "$BACKDROP_PID" ]] || return 1
    local pid
    pid="$(cat "$BACKDROP_PID" 2>/dev/null)"
    [[ -n "$pid" ]] && kill -0 "$pid" 2>/dev/null && printf '%s' "$pid"
}

backdrop_start() {
    backdrop_pid >/dev/null && return 0
    [[ -x "$BACKDROP" ]] || return 0
    local size width display
    size="$(sidebar_size)" || return 0
    width="$(( ${size%x*} + 4 ))"
    display="$(compositor_display)" || return 0
    WAYLAND_DISPLAY="$display" setsid "$BACKDROP" \
        --x "$BAR_EDGE" --width "$width" --color "$BACKDROP_COLOR" \
        >/dev/null 2>&1 </dev/null &
    printf '%s\n' "$!" >"$BACKDROP_PID"
}

# Only ever signals an existing backdrop: one started while the app is already
# mapped lands *above* it (layer surfaces stack in creation order) and would
# cover the sidebar, so a missing backdrop is left for the next launch.
backdrop_show() {
    local pid
    pid="$(backdrop_pid)" || return 0
    kill -USR2 "$pid" 2>/dev/null || true
}

backdrop_hide() {
    local pid
    pid="$(backdrop_pid)" && kill -USR1 "$pid" 2>/dev/null || true
}

backdrop_stop() {
    local pid
    pid="$(backdrop_pid)" && kill "$pid" 2>/dev/null || true
    rm -f "$BACKDROP_PID"
}

# --- lifecycle ------------------------------------------------------------

wait_for_ready() {
    for _ in {1..60}; do
        helper_alive && return 0
        sleep 0.1
    done
    return 1
}

wait_for_surface() {
    for _ in {1..120}; do
        mapped && return 0
        sleep 0.1
    done
    return 1
}

launch() {
    [[ -x "$HELPER" ]] || die "helper missing: $HELPER"
    [[ -x "$APPIMAGE" ]] || die "MultiTool launcher missing: $APPIMAGE"
    local size
    size="$(sidebar_size)" || die "cannot read output geometry"

    rm -f "$SOCKET" "$CTL" "$READY"
    backdrop_start
    setsid "$HELPER" \
        --listen-socket "$SOCKET_NAME" \
        --layer top \
        --interactivity all \
        --anchor left,top,bottom \
        --margin "${TOP_MARGIN},0,0,${LEFT_MARGIN}" \
        --size "$size" \
        --namespace "$NAMESPACE" \
        "$APPIMAGE" >/dev/null 2>&1 </dev/null &

    wait_for_ready || die "windowtolayer did not come up"
    wait_for_surface || die "sidebar surface did not appear"
}

show() {
    if ! helper_alive; then
        launch
        set_state shown
        ctl "place * ${LEFT_MARGIN} ${TOP_MARGIN}" || true
        refresh_waybar
        return 0
    fi
    ctl "place * ${LEFT_MARGIN} ${TOP_MARGIN}" || die "cannot reach the sidebar control socket"
    backdrop_show
    set_state shown
    refresh_waybar
}

hide() {
    helper_alive || { set_state hidden; refresh_waybar; return 0; }
    ctl "place * ${OFFSCREEN} ${TOP_MARGIN}" || die "cannot reach the sidebar control socket"
    backdrop_hide
    set_state hidden
    refresh_waybar
}

# A window started as an ordinary niri window cannot be turned into a layer
# surface in place: the helper owns the Wayland connection the app talks to.
adopt() {
    local pid
    pid="$(app_pid)"
    [[ -n "$pid" ]] || return 1
    helper_alive && return 1
    notify-send "MultiTool sidebar" "restarting MultiTool inside the sidebar" 2>/dev/null || true
    kill "$pid" 2>/dev/null || true
    for _ in {1..40}; do
        kill -0 "$pid" 2>/dev/null || break
        sleep 0.1
    done
    kill -9 "$pid" 2>/dev/null || true
    return 0
}

ensure() {
    if ! helper_alive; then
        adopt && launch || launch
        set_state shown
        ctl "place * ${LEFT_MARGIN} ${TOP_MARGIN}" || true
    fi
    backdrop_show
    if [[ "$(get_state)" == "hidden" ]]; then
        hide
    fi
    refresh_waybar
}

toggle() {
    if ! mapped; then
        show
        return 0
    fi
    if [[ "$(get_state)" == "hidden" ]]; then
        show
    else
        hide
    fi
}

refresh_waybar() {
    pkill -RTMIN+9 waybar 2>/dev/null || true
}

# --- waybar ---------------------------------------------------------------

status() {
    local class tooltip
    if mapped && [[ "$(get_state)" == "shown" ]]; then
        class="visible"
        tooltip="MultiTool sidebar"
    elif helper_alive; then
        class="hidden"
        tooltip="MultiTool sidebar: collapsed"
    else
        class="hidden"
        tooltip="MultiTool sidebar: closed"
    fi
    jq -cn --arg text "✦" --arg tooltip "$tooltip" --arg class "$class" \
        '{text: $text, tooltip: $tooltip, class: $class}'
}

case "${1:-}" in
    toggle) toggle ;;
    ensure | show) show ;;
    hide) hide ;;
    status) status ;;
    *)
        printf 'Usage: %s {toggle|ensure|show|hide|status}\n' "${0##*/}" >&2
        exit 2
        ;;
esac
