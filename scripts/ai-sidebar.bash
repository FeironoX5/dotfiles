#!/usr/bin/env bash

set -euo pipefail
export PATH="${HOME}/.local/bin:/usr/local/bin:/usr/bin:/bin:${PATH:-}"

readonly PID_FILE="${XDG_RUNTIME_DIR:-/tmp/user-${UID}}/ai-chat-layer.pid"
readonly STATE_FILE="${XDG_RUNTIME_DIR:-/tmp/user-${UID}}/ai-chat-layer.json"
readonly SERVICE="ai-chat-layer.service"

daemon_pid() {
    [[ -f "$PID_FILE" ]] && cat "$PID_FILE"
}

daemon_running() {
    local pid cmdline
    pid="$(daemon_pid || true)"
    [[ "$pid" =~ ^[0-9]+$ ]] || return 1
    kill -0 "$pid" 2>/dev/null || return 1
    [[ -r "/proc/${pid}/cmdline" ]] || return 1
    cmdline="$(tr '\0' ' ' <"/proc/${pid}/cmdline")"
    [[ "$cmdline" == *ai-chat-layer.py* ]]
}

start_daemon() {
    daemon_running && return
    systemctl --user start "$SERVICE"
    for _ in {1..30}; do daemon_running && return; sleep 0.1; done
    notify-send "DJ" "Layer daemon did not start; check $SERVICE"
    return 1
}

ensure_zotero() {
    local status
    status="$(curl --silent --max-time 0.4 --output /dev/null --write-out '%{http_code}' \
        http://127.0.0.1:23119/llm-for-zotero/mcp 2>/dev/null || true)"
    if [[ -z "$status" || "$status" == "000" ]]; then
        systemctl --user start --no-block dj-zotero.service 2>/dev/null || true
    fi
}

toggle() {
    start_daemon
    local layer_state
    layer_state="$(jq -r '.state // "hidden"' "$STATE_FILE" 2>/dev/null || printf hidden)"
    case "$layer_state" in
        hidden | hiding) ensure_zotero ;;
    esac
    kill -USR1 "$(daemon_pid)"
    pkill -RTMIN+9 waybar 2>/dev/null || true
}

show() {
    start_daemon
    ensure_zotero
    local layer_state
    layer_state="$(jq -r '.state // "hidden"' "$STATE_FILE" 2>/dev/null || printf hidden)"
    case "$layer_state" in
        visible | showing) ;;
        *) kill -USR2 "$(daemon_pid)" ;;
    esac
    pkill -RTMIN+9 waybar 2>/dev/null || true
}

hide() {
    daemon_running || return 0
    local layer_state
    layer_state="$(jq -r '.state // "hidden"' "$STATE_FILE" 2>/dev/null || printf hidden)"
    case "$layer_state" in
        hidden | hiding) ;;
        *) kill -HUP "$(daemon_pid)" ;;
    esac
    pkill -RTMIN+9 waybar 2>/dev/null || true
}

status() {
    local class="offline" layer_state="stopped" tip="DJ: stopped"
    if daemon_running; then
        layer_state="$(jq -r '.state // "hidden"' "$STATE_FILE" 2>/dev/null || printf hidden)"
        case "$layer_state" in
            visible | showing) class="visible" ;;
            hiding | hidden) class="hidden" ;;
            error) class="blocked" ;;
        esac
        tip="DJ: $layer_state"
    fi
    jq -cn --arg text "✦" --arg tooltip "$tip" --arg class "$class" \
        '{text: $text, tooltip: $tooltip, class: $class}'
}

case "${1:-}" in
    toggle) toggle ;;
    show) show ;;
    hide) hide ;;
    status) status ;;
    *) printf 'Usage: %s {toggle|show|hide|status}\n' "${0##*/}" >&2; exit 2 ;;
esac
