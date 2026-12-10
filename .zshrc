# ============ Configuración base ============
export PATH="$HOME/.local/bin:$PATH"
eval "$(starship init zsh)"
export TERMINAL=kitty

# zoxide: 'z carpeta' salta a cualquier carpeta visitada antes, 'zi' abre selector
command -v zoxide &>/dev/null && eval "$(zoxide init zsh)"

# ============ Completado inteligente ============
autoload -Uz compinit && compinit
zstyle ':completion:*' menu select=long
zstyle ':completion:*' matcher-list '' 'm:{a-z}={A-Z}' 'm:{a-zA-Z}={A-Za-z}' 'r:|[._-]=* r:|=* l:|=*'
eval "$(dircolors -b)"

# ============ Aliases optimizados ============
alias cat='bat'
alias catn='bat --style=plain'
alias catnp='bat --style=plain --paging=never'
alias v='nvim'

# ls
alias ll='lsd -lh --group-dirs=first'
alias la='lsd -a --group-dirs=first'
alias l='lsd --group-dirs=first'
alias lla='lsd -lha --group-dirs=first'
alias ls='lsd --group-dirs=first'

alias ..='cd ..'
alias ....='cd ../../'
alias ......='cd ../../../'
alias work='cd ~/work'
alias practice='cd ~/practice'

# manage
alias py="python3"
alias pyk="python3 manage.py makemigrations"
alias pym="python3 manage.py migrate"
alias pyr="python3 manage.py runserver"
alias pyc="python3 manage.py collectstatic"

# git
alias ga="git add ."
alias gc="git commit -m"
alias gp="git push"

alias venv='source .venv/bin/activate || source venv/bin/activate || source env/bin/activate'
alias res='/home/heracle/work/respaldos/respaldos-todos.sh'

# antigravity (alias auto-referente: el shell no re-expande el mismo nombre
# dos veces, asi que esto llama al binario real 'agy' con la flag agregada)
alias agy="agy --dangerously-skip-permissions"

# ============ Funciones Pro ============
o() { nvim $(fzf --preview='bat --style=numbers --color=always --line-range :500 {}') }

own() {
  local dir=$(find ~ -type d -not -path '*/.*' | fzf --preview 'lsd -1 --tree --depth 1 {}')
  [ -z "$dir" ] && return 1
  cd "$dir" && {
    [ -f ".venv/bin/activate" ] && source .venv/bin/activate
    nvim .
  }
}

# ============ Funciones portadas de PowerShell (ver ~/.config/zsh/) ============
[ -f "$HOME/.config/zsh/functions.zsh" ] && source "$HOME/.config/zsh/functions.zsh"
[ -f "$HOME/.config/zsh/rfotos.zsh" ] && source "$HOME/.config/zsh/rfotos.zsh"
[ -f "$HOME/.config/zsh/django.zsh" ] && source "$HOME/.config/zsh/django.zsh"

# ============ Carga de plugins ============
source /usr/share/zsh-autosuggestions/zsh-autosuggestions.zsh 2>/dev/null
source /usr/share/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh 2>/dev/null
[ -f "$HOME/.local/share/zsh/plugins/sudo/sudo.plugin.zsh" ] && source "$HOME/.local/share/zsh/plugins/sudo/sudo.plugin.zsh"
[ -f "/usr/share/sudo-plugin/sudo.plugin.zsh" ] && source "/usr/share/sudo-plugin/sudo.plugin.zsh"

# ============ Integraciones opcionales (solo si existen en esta máquina) ============
[ -d "$HOME/anaconda3" ] && eval "$($HOME/anaconda3/bin/conda shell.zsh hook)" && conda deactivate
[ -f "$HOME/.railway/env" ] && source "$HOME/.railway/env"

# ============ Añadido al restaurar en Ubuntu 26.04 ============
export NVM_DIR="$HOME/.nvm"
[ -s "$NVM_DIR/nvm.sh" ] && source "$NVM_DIR/nvm.sh"
[ -f "$HOME/.atuin/bin/env" ] && source "$HOME/.atuin/bin/env"
command -v atuin &>/dev/null && eval "$(atuin init zsh)"

# Cursor de kitty: rota por los colores de Gruvbox en cada prompt (solo con el tema gruvbox-dark)
_gruvbox_cursor=(fb4934 fe8019 fabd2f b8bb26 8ec07c 83a598 d3869b)
_gruvbox_cursor_i=0
_gruvbox_cursor_precmd() {
  [[ "$(<~/.config/kitty/.current-theme 2>/dev/null)" == gruvbox-dark ]] || { printf '\e]112\a'; return }
  printf '\e]12;#%s\a' "${_gruvbox_cursor[$(( _gruvbox_cursor_i % ${#_gruvbox_cursor} + 1 ))]}"
  (( _gruvbox_cursor_i++ ))
}
autoload -Uz add-zsh-hook && add-zsh-hook precmd _gruvbox_cursor_precmd
