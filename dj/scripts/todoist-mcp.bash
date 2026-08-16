#!/usr/bin/env bash

set -euo pipefail

readonly token_file="${TODOIST_TOKEN_FILE:-${HOME}/.config/secrets/todoist_token}"

if [[ ! -r "${token_file}" ]]; then
  printf 'Todoist token is missing or unreadable: %s\n' "${token_file}" >&2
  exit 1
fi

IFS= read -r TODOIST_API_KEY < "${token_file}" || true
if [[ -z "${TODOIST_API_KEY}" ]]; then
  printf 'Todoist token is empty: %s\n' "${token_file}" >&2
  exit 1
fi

export TODOIST_API_KEY
export PATH="${HOME}/.local/bin:/usr/local/bin:/usr/bin:/bin:${PATH:-}"

exec npx --yes @doist/todoist-mcp@12.5.7
