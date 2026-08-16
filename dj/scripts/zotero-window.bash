#!/usr/bin/env bash

set -euo pipefail

readonly ZOTERO_APP_ID="org.zotero.Zotero"
readonly CONTROL_PORT="23120"
readonly USER_MANAGER_MACHINE="$(id -un)@.host"

zotero_window_id() {
    niri msg -j windows |
        jq -r --arg app_id "$ZOTERO_APP_ID" \
            'first(.[] | select(.app_id == $app_id) | .id) // empty'
}

show_window() {
    local window_id

    window_id="$(zotero_window_id)"
    if [[ -n "$window_id" ]] && ! send_command "SHOW"; then
        # Support the currently running pre-install instance until its one-time
        # restart loads the background add-on.
        niri msg action focus-window --id "$window_id"
        return
    fi

    systemctl --user --machine="$USER_MANAGER_MACHINE" \
        start --no-block dj-zotero.service
    for _ in {1..120}; do
        if send_command "SHOW"; then
            for _ in {1..50}; do
                window_id="$(zotero_window_id)"
                if [[ -n "$window_id" ]]; then
                    niri msg action focus-window --id "$window_id"
                    return
                fi
                sleep 0.1
            done
        fi
        sleep 0.1
    done

    notify-send "Zotero" "The background service started, but its window did not appear."
    return 1
}

send_command() {
    local command="$1"

    (
        exec 3<>"/dev/tcp/127.0.0.1/$CONTROL_PORT"
        printf '%s\n' "$command" >&3
    ) 2>/dev/null
}

open_zotero() {
    show_window
    if (($# == 0)); then
        return
    fi

    /usr/bin/flatpak run \
        --branch=beta \
        --arch=x86_64 \
        --command=zotero \
        --file-forwarding \
        org.zotero.Zotero \
        -url '@@u' "$@" '@@'
    show_window
}

case "${1:-show}" in
    show)
        show_window
        ;;
    open)
        shift
        open_zotero "$@"
        ;;
    *)
        printf 'Usage: %s {show|open [URL ...]}\n' "$0" >&2
        exit 2
        ;;
esac
