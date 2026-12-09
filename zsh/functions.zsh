# ==============================================================================
# Portado del perfil de PowerShell (Windows) a zsh/Linux
# ==============================================================================

# ============ 1. Historial y atajos de línea de comandos ============
# Equivalente a las opciones de PSReadLine: sin duplicados, historial grande
setopt HIST_IGNORE_ALL_DUPS
setopt HIST_IGNORE_SPACE
HISTSIZE=20000
SAVEHIST=20000

# Flechas arriba/abajo: filtran el historial por lo que ya escribiste
# (equivalente a HistorySearchBackward/Forward de PSReadLine)
autoload -Uz up-line-or-beginning-search down-line-or-beginning-search
zle -N up-line-or-beginning-search
zle -N down-line-or-beginning-search
bindkey '^[[A' up-line-or-beginning-search
bindkey '^[[B' down-line-or-beginning-search

# Ctrl+Flechas: moverse por palabras
bindkey '^[[1;5D' backward-word
bindkey '^[[1;5C' forward-word

# zsh-autosuggestions ya cubre la sugerencia gris (equivalente a PredictionSource);
# Ctrl+F acepta completa, Alt+F palabra a palabra (igual que en el perfil de PS)
bindkey '^F' autosuggest-accept
bindkey '^[f' forward-word

# Árbol de directorios (equivalente a 'lt' del perfil de PowerShell)
alias lt='lsd --tree --depth=2'

# ============ 2. Git ============
alias gs='git status'
alias gd='git diff'
alias glog='git log --oneline --graph --decorate --all'
command -v lazygit &>/dev/null && alias lg='lazygit'

# ============ 3. Utilidades de sistema ============

# Recargar la config de zsh sin abrir otra terminal
reload() {
    source ~/.zshrc
    echo "⚡ Zsh recargado."
}

# Cuánto tarda en arrancar zsh (equivalente a perfil-tiempo)
zsh-tiempo() {
    for i in 1 2 3; do
        /usr/bin/time -f "%e s" zsh -i -c exit 2>&1 | tail -1
    done
}

# Qué proceso está usando un puerto. Ejemplo: puerto 8080
puerto() {
    if [[ -z "$1" ]]; then
        echo "⚠️  Indica un puerto. Ejemplo: puerto 8080"
        return 1
    fi
    ss -ltnp "sport = :$1" 2>/dev/null
    lsof -i ":$1" -sTCP:LISTEN 2>/dev/null
}

# Mata lo que esté ocupando un puerto. Ejemplo: matar-puerto 8000
matar-puerto() {
    if [[ -z "$1" ]]; then
        echo "⚠️  Indica un puerto. Ejemplo: matar-puerto 8000"
        return 1
    fi
    if ! fuser -k "$1"/tcp 2>/dev/null; then
        echo "Nada escuchando en el puerto $1."
        return 1
    fi
    echo "✅ Liberado el puerto $1."
}

# Los 10 procesos que más RAM consumen
top-mem() {
    ps -eo pid,comm,%mem,rss --sort=-%mem | head -11 | \
        awk 'NR==1{print "PID","NOMBRE","%MEM","RAM(MB)"; next} {printf "%s %s %s %.1f\n",$1,$2,$3,$4/1024}' | \
        column -t
}

# Buscar archivos por nombre en el directorio actual (recursivo)
buscar() {
    if [[ -z "$1" ]]; then
        echo "⚠️  Indica un nombre a buscar. Ejemplo: buscar factura"
        return 1
    fi
    find . -iname "*$1*" 2>/dev/null
}

# ============ 4. Ayuda: lista los atajos y comandos personalizados ============
ayuda() {
    local filtro="$1"
    local -a secciones comandos descripciones
    local encontrados=0

    _ayuda_fila() {
        local seccion="$1" cmd="$2" desc="$3"
        if [[ -n "$filtro" && "$cmd$desc" != *"$filtro"* ]]; then
            return
        fi
        if [[ "$seccion" != "$_ayuda_ultima_seccion" ]]; then
            [[ -n "$_ayuda_ultima_seccion" ]] && echo ""
            echo -e "\033[1;36m  $seccion\033[0m"
            _ayuda_ultima_seccion="$seccion"
        fi
        printf "\033[1;33m    %-20s\033[0m \033[0;37m%s\033[0m\n" "$cmd" "$desc"
        ((encontrados++))
    }
    local _ayuda_ultima_seccion=""

    echo ""
    if [[ -n "$filtro" ]]; then
        echo -e "\033[1;35m  🔎 Resultados para '$filtro'\033[0m"
    else
        echo -e "\033[1;35m  ⚡ TU TERMINAL — atajos y comandos\033[0m"
        echo -e "\033[0;90m     Filtra escribiendo, por ejemplo: ayuda git\033[0m"
    fi

    _ayuda_fila "⌨️  ATAJOS DE LÍNEA DE COMANDOS"   "Ctrl+R"        "Buscar en el historial con fzf (difuso)"
    _ayuda_fila "⌨️  ATAJOS DE LÍNEA DE COMANDOS"   "↑ / ↓"         "Historial filtrado por lo que ya escribiste"
    _ayuda_fila "⌨️  ATAJOS DE LÍNEA DE COMANDOS"   "Ctrl+F"        "Aceptar la sugerencia gris completa"
    _ayuda_fila "⌨️  ATAJOS DE LÍNEA DE COMANDOS"   "Tab"           "Menú de autocompletado"
    _ayuda_fila "⌨️  ATAJOS DE LÍNEA DE COMANDOS"   "Ctrl+←/→"      "Mover el cursor por palabras"

    _ayuda_fila "📂 NAVEGACIÓN Y LISTADOS"          ".. / .... / ......" "Subir 1, 2 o 3 niveles"
    _ayuda_fila "📂 NAVEGACIÓN Y LISTADOS"          "ls/ll/la/lla"  "Listados con lsd (iconos y colores)"
    _ayuda_fila "📂 NAVEGACIÓN Y LISTADOS"          "own"           "Selector fzf de carpetas + activa venv + abre nvim"
    _ayuda_fila "📂 NAVEGACIÓN Y LISTADOS"          "o"             "Selector fzf de archivos (preview bat) + abre nvim"

    _ayuda_fila "🛠️  HERRAMIENTAS"                  "cat"           "Ver archivo con sintaxis coloreada (bat)"
    _ayuda_fila "🛠️  HERRAMIENTAS"                  "buscar <n>"    "Buscar archivos por nombre"
    _ayuda_fila "🛠️  HERRAMIENTAS"                  "venv"          "Activar entorno virtual (.venv/venv/env)"

    _ayuda_fila "🌿 GIT"                            "ga / gc / gp"  "git add . / commit -m / push"
    _ayuda_fila "🌿 GIT"                            "gs / gd"       "git status / git diff"
    _ayuda_fila "🌿 GIT"                            "glog"          "Historial en una línea con grafo de ramas"
    command -v lazygit &>/dev/null && _ayuda_fila "🌿 GIT" "lg" "lazygit: interfaz visual de git"

    _ayuda_fila "🐍 PYTHON / DJANGO"                "py"            "python3"
    _ayuda_fila "🐍 PYTHON / DJANGO"                "pyk/pym/pyr/pyc" "makemigrations / migrate / runserver / collectstatic"

    _ayuda_fila "⚙️  SISTEMA"                        "puerto <n>"    "Ver qué proceso ocupa un puerto"
    _ayuda_fila "⚙️  SISTEMA"                        "matar-puerto <n>" "Matar el proceso que ocupa un puerto"
    _ayuda_fila "⚙️  SISTEMA"                        "top-mem"       "Los 10 procesos que más RAM consumen"
    _ayuda_fila "⚙️  SISTEMA"                        "reload"        "Recargar zsh sin reiniciar la terminal"
    _ayuda_fila "⚙️  SISTEMA"                        "zsh-tiempo"    "Medir cuánto tarda en arrancar zsh"

    _ayuda_fila "📌 PROYECTOS"                      "res"           "Ejecutar respaldos-todos.sh"
    _ayuda_fila "📌 PROYECTOS"                      "rfotos"        "Ver y renombrar las imágenes de esta carpeta"
    _ayuda_fila "📌 PROYECTOS"                      "agy"           "agy con permisos omitidos"

    echo ""
    if (( encontrados == 0 )); then
        echo -e "\033[0;90m  Sin coincidencias para '$filtro'.\033[0m"
        echo ""
    fi
    unfunction _ayuda_fila
}
alias atajos='ayuda'
