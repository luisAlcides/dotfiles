# Configuración base
eval "$(starship init zsh)"
export PATH=$HOME/.local/bin:/opt/nvim-linux64/bin:$PATH
export TERMINAL=kitty
# Completado inteligente
autoload -Uz compinit && compinit
zstyle ':completion:*' menu select=long
zstyle ':completion:*' matcher-list '' 'm:{a-z}={A-Z}' 'm:{a-zA-Z}={A-Za-z}' 'r:|[._-]=* r:|=* l:|=*'
eval "$(dircolors -b)"

# Aliases optimizados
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

#antigravity
alias agy=agy --yes


alias venv='source .venv/bin/activate || source venv/bin/activate || source env/bin/activate'

# Funciones Pro
o() { nvim $(fzf --preview='bat --style=numbers --color=always --line-range :500 {}') }

own() {
  local dir=$(find ~ -type d -not -path '*/.*' | fzf --preview 'lsd -1 --tree --depth 1 {}')
  [ -z "$dir" ] && return 1
  cd "$dir" && {
    [ -f ".venv/bin/activate" ] && source .venv/bin/activate
    nvim .
  }
}

# Carga de plugins (Fedora usa rutas específicas)
source /usr/share/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh 2>/dev/null
source /usr/share/zsh-autosuggestions/zsh-autosuggestions.zsh 2>/dev/null

# Conda (se mantiene tu bloque original)
eval "$(/home/heracle/anaconda3/bin/conda shell.zsh hook)"
conda deactivate


alias res='/home/heracle/work/respaldos/respaldos-todos.sh'


# Added by Antigravity CLI installer
export PATH="/home/heracle/.local/bin:$PATH"

# Función rápida para renombrar imágenes en la misma terminal usando Chafa
rfotos() {
    # Permitir coincidencia de mayúsculas/minúsculas y globs nulos
    setopt localoptions nullglob nocaseglob

    local -a files
    files=(*.(jpg|jpeg|png|gif|webp|bmp|tiff|tif|avif))

    # Validar que existan archivos de imagen
    if (( ${#files} == 0 )); then
        echo "❌ No se encontraron imágenes en esta carpeta."
        return 1
    fi

    # Verificar si chafa está instalado
    if ! command -v chafa &> /dev/null; then
        echo "⚠️  'chafa' no está instalado. Instálalo primero (ej: sudo apt install chafa)"
        return 1
    fi

    for f in "${files[@]}"; do
        clear
        echo "======================================================================="
        echo " Archivo actual: $f"
        echo "======================================================================="
        echo ""

        # Muestra la imagen usando chafa optimizada para terminales modernas
        chafa --size=x35 "$f"

        echo ""
        echo "-----------------------------------------------------------------------"
        echo -n "✍️  Nuevo nombre (sin extensión) [Enter en blanco para saltar]: "
        read nuevo
        
        # Si presionas Enter en blanco, salta la imagen intacta
        if [[ -z "$nuevo" ]]; then
            echo "⏭️  Imagen saltada sin cambios."
            continue
        fi
        
        # Lógica de renombrado con numeración secuencial automática (-1, -2, etc.)
        local base="$nuevo"
        local ext="${f##*.}"
        local destino="$base.$ext"
        
        # Si pones exactamente el mismo nombre que ya tiene, pasa de largo de forma segura
        if [[ "$f" == "$destino" ]]; then
            echo "ℹ️ El archivo ya tiene ese nombre."
            continue
        fi
        
        # Bucle para añadir -1, -2, etc., si el nombre ya está ocupado por otro archivo
        if [[ -f "$destino" ]]; then
            local contador=1
            while [[ -f "${base}-${contador}.${ext}" ]]; do
                ((contador++))
            done
            destino="${base}-${contador}.${ext}"
            echo "⚠️  ¡Nombre repetido! Guardado automáticamente como: $destino"
        else
            echo "✅ Renombrado con éxito a: $destino"
        fi
        
        mv "$f" "$destino"
        sleep 0.4
    done
    
    clear
    echo "🎉 ¡Listo! Todas las imágenes de la carpeta han sido procesadas."
}

# >>> railway initialize >>>
source "$HOME/.railway/env"
# <<< railway initialize <<<
alias agy="agy --dangerously-skip-permissions"

