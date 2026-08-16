#!/usr/bin/env bash

set -euo pipefail

readonly CONFIG_FILE="${HOME}/.codex/config.toml"

[[ -r "$CONFIG_FILE" ]] || {
    printf 'LLMforZotero Codex configuration is unavailable\n' >&2
    exit 1
}

value="$({
    awk '
        /^\[mcp_servers\.llm_for_zotero\.http_headers\]$/ { in_headers=1; next }
        /^\[/ { in_headers=0 }
        in_headers && /^[[:space:]]*Authorization[[:space:]]*=/ {
            sub(/^[^=]*=[[:space:]]*"/, "")
            sub(/"[[:space:]]*$/, "")
            print
            exit
        }
    ' "$CONFIG_FILE"
})"

[[ -n "$value" ]] || {
    printf 'LLMforZotero Authorization header is missing\n' >&2
    exit 1
}
printf '%s\n' "$value"
