#!/usr/bin/env bash

set -euo pipefail
export PATH="${HOME}/.local/bin:/usr/local/bin:/usr/bin:/bin:${PATH:-}"

readonly DJ_CORE="${HOME}/Projects/misc/dj"
readonly DJ_SECRETS="${XDG_CONFIG_HOME:-${HOME}/.config}/secrets/dj.env"

if [[ -r "$DJ_SECRETS" ]]; then
    set -a
    # shellcheck disable=SC1090
    source "$DJ_SECRETS"
    set +a
fi

export MCP_UI_VIEWER=off

cd "$DJ_CORE"
exec pi --session-id dj --name "DJ"
