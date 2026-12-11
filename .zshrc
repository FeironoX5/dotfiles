# ============================================================================
# ~/.zshrc — поведение оболочки. Ни строчки про внешний вид промпта здесь
# нет: цвета/символы/формат живут только в ~/.config/starship.toml.
# Секции и доказательства ниже — из референсов:
#   M  mitchellh/config.fish  — ранний выход, PATH до промпта, ssh-agent,
#                              без greeting, секции
#   Z  @zyvop1               — STARSHIP_LOG=trace + starship timings
#   C  catppuccin/starship    — palette = lock поверх всех модулей
#   T  typecraft-dev zshrc    — eval starship после compinit, zoxide/fzf рядом
#   F  folke/dot              — git_status с count-иконками, пороги battery,
#                              gcloud off, git_metrics on
# ============================================================================

# --- P1. Только интерактивно (mitchellh: ранний выход) ----------------------
# Скрипты/scp/CI не платят за плагины и промпт. proof: `zsh -c 'echo $PROMPT'` пусто.
[[ -o interactive ]] || return 0

# --- P2. Окружение ДО compinit (mitchellh: PATH в секции Vars, до prompt) ---
typeset -U path PATH
export PATH="$HOME/.local/bin:$HOME/scripts:$PATH"
export PATH="$PATH:$HOME/go/bin:$HOME/Devtools/flutter/bin:$HOME/.pub-cache/bin"
export PATH="$HOME/.local/kitty.app/bin:/home/glebkiva/.kimi-code/bin:$PATH"
export PATH="/home/glebkiva/fvm/bin:$PATH"
if [[ -r "$HOME/keys/todoist.txt" ]]; then
  export TODOIST_API_TOKEN="$(<"$HOME/keys/todoist.txt")"
fi
# proof: `zsh -ic 'print $#path'`; повторный source не плодит дубли.

# --- P3. История — данные оболочки, не промпта ------------------------------
HISTSIZE=50000 SAVEHIST=50000 HISTFILE="$HOME/.zsh_history"
setopt EXTENDED_HISTORY SHARE_HISTORY INC_APPEND_HISTORY
setopt HIST_IGNORE_SPACE HIST_SAVE_NO_DUPS HIST_REDUCE_BLANKS
setopt HIST_VERIFY HIST_EXPIRE_DUPS_FIRST
# proof: `echo ' secret'` не появляется; `!!` печатается до Enter (histverify).

# --- P4. Поведение оболочки --------------------------------------------------
setopt AUTO_CD AUTO_PUSHD PUSHD_IGNORE_DUPS PUSHD_SILENT
setopt INTERACTIVE_COMMENTS NO_BEEP
unsetopt CORRECT CORRECT_ALL
# proof: `setopt | grep -E '^(AUTO_CD|NO_BEEP)$'`.

# --- P5. Completion: раз в сутки из дампа, потом -C --------------------------
autoload -Uz compinit
zmodload zsh/stat

if [[ -f ~/.zcompdump ]] && {
  zstat -A dump +mtime ~/.zcompdump &&
  (( EPOCHSECONDS - dump[1] < 86400 ))
}; then
  compinit -C -d ~/.zcompdump
else
  compinit -d ~/.zcompdump
fi

# select=1: один кандидат — вставляем, несколько — меню по стрелкам.
zstyle ':completion:*' menu select=1
zstyle ':completion:*' matcher-list 'm:{a-z}={A-Za-z}' 'r:|[._-]=* r:|=*'
zstyle ':completion:*' list-colors "${(s.:.)LS_COLORS}"
# Без format: общий format рисует заголовок тега и повторяет его бесконечно,
# когда кандидатов ноль («── `local directory' or `corrections'»).
zstyle ':completion:*' completer _expand _complete _ignored
zstyle ':completion:*' use-cache on
zstyle ':completion:*' cache-path ~/.zsh/cache
# proof: pty-тест `cd <TAB>` → список каталогов; `cd scripts/<TAB>` → пусто
#        (в ~/scripts нет подкаталогов); mtime дампа между стартами неизменен.

# --- P6. Клавиши: без стрелок, всё на ctrl/alt (схема Zed) -------------------
# Сверено с ~/.dotfiles/.config/zed/keymap.json:
#   alt-h/l      = pane::ActivatePrevious/NextItem    -> слово назад/вперёд
#   ctrl-alt-h/l = MoveTo{PreviousWordStart,NextWordEnd} -> по словам
#   ctrl-j/k     = menu::SelectNext/Previous           -> меню автодополнения
#   ctrl-w       = SelectAroundDelimiters              -> удалить слово назад
# Стрелки намеренно НЕ используются: вызов стрелки в истории — ctrl-p/ctrl-n.
# menu-select НЕ регистрируем руками: compinit сам делает
# `zle -C menu-select .menu-select _main_complete`, а повторная регистрация
# ломает `source ~/.zshrc` («invalid widget .menu-select»).
autoload -Uz up-line-or-beginning-search down-line-or-beginning-search
zle -N up-line-or-beginning-search
zle -N down-line-or-beginning-search

# История и движение по строке — без стрелок.
bindkey '^P' up-line-or-beginning-search      # Ctrl-P: назад по истории (префикс)
bindkey '^N' down-line-or-beginning-search    # Ctrl-N: вперёд по истории (префикс)
bindkey '^A' beginning-of-line
bindkey '^E' end-of-line

# Слова: alt-h/l (как в Zed), ctrl-alt-h/l — по словам, ctrl-h/l — по subword.
bindkey '^[h' backward-word
bindkey '^[l' forward-word
bindkey '^[[1;3D' backward-word               # ctrl-alt-h (kitty/ghostty кодировка)
bindkey '^[[1;3C' forward-word
bindkey '^H' backward-delete-char
bindkey '^W' backward-kill-word
bindkey '^U' kill-whole-line

# Меню автодополнения: ctrl-k открывает/листает, ctrl-j = Enter (не трогаем).
bindkey '^K' menu-select

# Vim normal-mode: Esc, затем h/j/k/l/w/b/e/0/$ — как в редакторе Zed.
bindkey -M vicmd 'h' vi-backward-char
bindkey -M vicmd 'j' down-line-or-beginning-search
bindkey -M vicmd 'k' up-line-or-beginning-search
bindkey -M vicmd 'l' vi-forward-char
bindkey -M vicmd 'w' vi-forward-word
bindkey -M vicmd 'b' vi-backward-word
bindkey -M vicmd 'e' vi-forward-end-of-word
bindkey -M vicmd '0' vi-beginning-of-line
bindkey -M vicmd '$' vi-end-of-line
# proof: `bindkey '^P'` → up-line-or-beginning-search; `zle -l` → 3 виджета.

# --- P7. Интеграции (typecraft: сразу после compinit, до плагинов) -----------
command -v zoxide >/dev/null && eval "$(zoxide init zsh)"
command -v fzf >/dev/null && {
  # fzf --zsh перехватывает Tab под свой виджет; для обычного cd/путей он
  # бесполезен (нужен триггер **) и молча ломает штатное дополнение.
  # Оставляем только Ctrl-R / Ctrl-T, Tab возвращаем completion.
  eval "$(fzf --zsh)"
  bindkey '^I' expand-or-complete
}
# proof: `whence -w z fzf-history-widget`.

# --- P8. Плагины автодополнения/подсветки ------------------------------------
# autosuggestions ДО syntax-highlighting; syntax-highlighting последним.
PLUGINS="$HOME/.oh-my-zsh/custom/plugins"
source "$PLUGINS/zsh-autosuggestions/zsh-autosuggestions.zsh"
export ZSH_AUTOSUGGEST_HIGHLIGHT_STYLE='fg=#6c7086,italic'
export ZSH_AUTOSUGGEST_STRATEGY=(history completion)
# proof: `whence -w _zsh_autosuggest_start`.

# --- P9. ГРАНИЦА: единственное место, где zsh знает про starship -------------
eval "$(starship init zsh)"

# --- P10. Ghostty shell-integration (mitchellh) ------------------------------
# Только zsh, запущенный Ghostty; `exec zsh`/tmux требуют ручного source.
# Ставим после starship, чтобы PS1 уже был звёздным: скрипт проверяет
# наличие 133;A в PS1 и сам решает, писать ли запасной 133;P.
# proof: скрипт сам делает `[[ -o interactive ]] || return 0`.
if [[ -n ${GHOSTTY_RESOURCES_DIR:-} && -f "$GHOSTTY_RESOURCES_DIR/shell-integration/zsh/ghostty-integration" ]]; then
  source "$GHOSTTY_RESOURCES_DIR/shell-integration/zsh/ghostty-integration"
fi
# Fallback: если Ghostty не выставил переменную (systemd-run / старые сборки),
# берём стандартный путь дистрибутива.
if [[ -z ${GHOSTTY_RESOURCES_DIR:-} && -f /usr/share/ghostty/shell-integration/zsh/ghostty-integration && -n ${GHOSTTY_SHELL_FEATURES:-} ]]; then
  source /usr/share/ghostty/shell-integration/zsh/ghostty-integration
fi

# --- P11. Подсветка синтаксиса — строго последней -----------------------------
source "$PLUGINS/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh"
# proof: `whence -w _zsh_highlight`; `echno` красным.

# --- P12. nvm лениво (0.25 с не платится на старт) -----------------------------
export NVM_DIR="$HOME/.nvm"
nvm() {
  unfunction nvm node 2>/dev/null
  [ -s "$NVM_DIR/nvm.sh" ] && . "$NVM_DIR/nvm.sh"
  [ -s "$NVM_DIR/bash_completion" ] && . "$NVM_DIR/bash_completion"
  nvm "$@"
}
node() { nvm "$@"; }
# proof: `whence -w nvm node` → function; `nvm --version` → 0.39.0.

# --- P12. Функции (не менять — перенесены дословно) ---------------------------
flatdelete() {
  local app_id
  app_id=$(flatpak list --columns=application | grep -i "$1" | head -n 1)
  if [ -n "$app_id" ]; then
    flatpak remove "$app_id"
  else
    echo "Приложение по запросу '$1' не найдено"
  fi
}

gg() { git clone "https://github.com/$1.git" }

fj:ghprs() {
  local author="${1:-$(gh api user --jq .login)}"
  gh pr list --author "$author" --json number,title,headRefName,baseRefName,commits |
    jq -r '.[] |
        "#\(.number) \(.title)",
        "  \(.headRefName) → \(.baseRefName)  [\(.commits | length) commit(s)]",
        "  latest: \(.commits[-1].messageHeadline)",
        ""'
}

fj:todos() {
  leasot -S --reporter json ${(f)"$(git ls-files)"} "$@" 2>/dev/null |
    jq -r '.[] | "\(.tag | if . == "TODO" then "\u001b[33mTODO\u001b[0m" else . end): \(.text) \u001b[33m\(.file):\(.line)\u001b[0m"'
}

fj:uml() {
  local mmd
  mmd=$(mktemp /tmp/uml_XXXXXX.mmd)
  auto-uml --source-code . --no-mermaid -d "$mmd" || return
  perl -i -pe 's/\b[a-z][a-z0-9_]*_([A-Z][A-Za-z0-9]+)\b/$1/g' "$mmd"
  mmdc -i "$mmd" -o uml.svg -q || return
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

# --- P13. cdr: подниматься вверх, пока в текущем каталоге нет .git --------------
# `cd ..` повторяется до корня; останавливается, как только найден .git.
cdr() {
  while [[ ! -d .git && "$PWD" != "/" ]]; do
    cd .. || return 1
  done
  [[ -d .git ]] || { echo "cdr: .git не найден, дошёл до /" >&2; return 1; }
}
# proof: `cd ~/docs/x && cdr && pwd` → корень репозитория выше по дереву.

# --- P13. Алиасы (не менять — перенесены дословно) -----------------------------
alias tp='topydo'
alias tpc='topydo columns'
alias tpls='topydo ls -F "[%C>%D%X] %S (%u) %k"'
alias tl='~/scripts/todoist-log.py'
alias cdx='clear && codex resume'
alias cdx-um='codex-user-messages'
alias cl='clear'
alias ll='ls -lah'
alias l='ls -CF'
alias ls='ls --color=auto'
alias ..='cd ..'
alias ...='cd ../..'
alias ~='cd ~'
alias gs='git status'
alias ga='git add'
alias gc='git commit'
alias gp='git push'
alias gclean='git clean -fd'
alias grep='grep --color=auto'
alias df='df -h'
alias du='du -h'
alias free='free -h'
alias mkdir='mkdir -p'
alias sl='ls'
alias twain='flatpak run io.github.andunieee.twain'
alias pia='pi --agent-dir "$HOME/.pi/profiles/a/agent"'
alias helios='ssh s408766@helios.cs.ifmo.ru -p 2222'
alias is='ps aux | grep'
export GIT_LFS_SKIP_PUSH=1
