# ── 1. p10k instant prompt — ПЕРВАЯ СТРОКА ────────────────────────────────────
if [[ -r "${XDG_CACHE_HOME:-$HOME/.cache}/p10k-instant-prompt-${(%):-%n}.zsh" ]]; then
  source "${XDG_CACHE_HOME:-$HOME/.cache}/p10k-instant-prompt-${(%):-%n}.zsh"
fi

# ── 2. Oh-My-Zsh ───────────────────────────────────────────────────────────────
export ZSH="$HOME/.oh-my-zsh"
ZSH_THEME="powerlevel10k/powerlevel10k"

plugins=(
  git
  sudo
  aliases
  common-aliases
  zsh-autosuggestions
  zsh-syntax-highlighting
  history-substring-search
  colored-man-pages
  command-not-found
  extract
  copyfile
  copypath
  systemd
  fzf-tab
)

zstyle ':omz:plugins:aliases' verbose yes

source $ZSH/oh-my-zsh.sh

# ── 3. История ─────────────────────────────────────────────────────────────────
HISTSIZE=50000
SAVEHIST=50000
HISTFILE=~/.zsh_history
setopt EXTENDED_HISTORY SHARE_HISTORY APPEND_HISTORY INC_APPEND_HISTORY
setopt HIST_IGNORE_DUPS HIST_IGNORE_ALL_DUPS HIST_FIND_NO_DUPS
setopt HIST_IGNORE_SPACE HIST_SAVE_NO_DUPS HIST_REDUCE_BLANKS

# ── 4. Completion ──────────────────────────────────────────────────────────────
zstyle ':completion:*' use-cache on
zstyle ':completion:*' cache-path ~/.zsh/cache
zstyle ':completion:*' matcher-list 'm:{a-zA-Z}={A-Za-z}'
zstyle ':completion:*' list-colors "${(s.:.)LS_COLORS}"
zstyle ':completion:*' format $'\e[2;37mCompleting %d\e[m'

# fzf-tab превью
zstyle ':fzf-tab:complete:cd:*' fzf-preview 'ls -la $realpath'
zstyle ':fzf-tab:complete:*' fzf-preview 'echo $realpath'

# ── 5. fzf ─────────────────────────────────────────────────────────────────────
eval "$(fzf --zsh)"

# ── 6. carapace ────────────────────────────────────────────────────────────────
if command -v carapace &>/dev/null; then
  export CARAPACE_BRIDGES='zsh,fish,bash'
  source <(carapace _carapace)
fi

# ── 7. zoxide ──────────────────────────────────────────────────────────────────
eval "$(zoxide init zsh)"

# ── 8. Навигация ───────────────────────────────────────────────────────────────
setopt AUTO_CD

# ── 9. Функции ─────────────────────────────────────────────────────────────────
flatdelete() {
  local app_id=$(flatpak list --columns=application | grep -i "$1" | head -n 1)
  if [ -n "$app_id" ]; then
    flatpak remove "$app_id"
  else
    echo "Приложение по запросу '$1' не найдено"
  fi
}
gitget() { git clone "https://github.com/$1.git" }
fj:ghprs() {
  local author="${1:-$(gh api user --jq .login)}"
  gh pr list --author "$author" --json number,title,headRefName,baseRefName,commits \
    | jq -r '.[] |
        "#\(.number) \(.title)",
        "  \(.headRefName) → \(.baseRefName)  [\(.commits | length) commit(s)]",
        "  latest: \(.commits[-1].messageHeadline)",
        ""'
}
fj:todos() {
  leasot -S --reporter json $(git ls-files) "$@" 2>/dev/null | \
  jq -r '.[] | "\(.tag | if . == "TODO" then "\u001b[33mTODO\u001b[0m" else . end): \(.text) \u001b[33m\(.file):\(.line)\u001b[0m"'
}
fj:uml() {
  local mmd=$(mktemp /tmp/uml_XXXXXX.mmd)
  auto-uml --source-code . --no-mermaid -d "$mmd"                      || return
  perl -i -pe 's/\b[a-z][a-z0-9_]*_([A-Z][A-Za-z0-9]+)\b/$1/g' "$mmd"
  local encoded=$(base64 -w0 < "$mmd")
  mmdc -i "$mmd" -o uml.svg -q                               || return
  rm -f "$mmd"
  xdg-open uml.svg
}
function caj() {
  git ls-files | grep -i "/$1\." | while IFS= read -r file; do
    echo "== $file:\n\`\`\`"
    cat "$file"
    echo "\`\`\`"
  done
}

# ── 10. Алиасы ────────────────────────────────────────────────────────────────
alias tp='topydo'
alias tpc='topydo columns'
alias tpa='topydo add'
alias tpls='topydo ls -F "[%C>%D%X] %S (%u) %k"'

alias tl='~/scripts/todoist-log.py'

alias cdx='clear && codex resume'
alias cdx-um='codex-user-messages'

alias cl='clear'
alias ll='ls -lah'
alias la='ls -A'
alias l='ls -CF'
alias ..='cd ..'
alias ...='cd ../..'
alias ....='cd ../../..'
alias ~='cd ~'

alias gs='git status'
alias ga='git add'
alias gaa='git add --all'
alias gc='git commit'
alias gcm='git commit -m'
alias gp='git push'
alias gpl='git pull'
alias gd='git diff'
alias gco='git checkout'
alias gcb='git checkout -b'
alias gb='git branch'
alias gbd='git branch -d'
alias glog='git log --oneline --decorate --graph --all'
alias gclean='git clean -fd'
alias gstash='git stash'
alias gpop='git stash pop'
alias cdr='cd "$(git rev-parse --show-toplevel)"'
alias helios='ssh s408766@helios.cs.ifmo.ru -P 2222'

# ── 11. PATH ──────────────────────────────────────────────────────────────────
export PATH=$HOME/.local/bin:$PATH
export PATH="$PATH:$HOME/go/bin"
export PATH="$PATH:$HOME/Devtools/flutter/bin"
export PATH="/home/glebkiva/fvm/bin:$PATH"
export PATH="$HOME/.local/kitty.app/bin:$PATH"
export PATH="$HOME/scripts:$PATH"
export TODOIST_API_TOKEN="$(cat ~/keys/todoist.txt)"

[[ ! -f ~/.p10k.zsh ]] || source ~/.p10k.zsh

export NVM_DIR="$HOME/.nvm"
[ -s "$NVM_DIR/nvm.sh" ] && \. "$NVM_DIR/nvm.sh"  # This loads nvm
[ -s "$NVM_DIR/bash_completion" ] && \. "$NVM_DIR/bash_completion"  # This loads nvm bash_completion

# >>> Codex installer >>>
export PATH="/home/glebkiva/.local/bin:$PATH"
# <<< Codex installer <<<

# kimi-code
export PATH="/home/glebkiva/.kimi-code/bin:$PATH"

export PATH="$PATH":"$HOME/.pub-cache/bin"
alias twain='flatpak run io.github.andunieee.twain'
alias td='twain --difftool'
alias pia='pi --agent-dir "$HOME/.pi/profiles/a/agent"'
