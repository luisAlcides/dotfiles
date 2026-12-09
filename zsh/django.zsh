# ==============================================================================
# Aviso de base de datos para Django (usa el comando `db`)
#   python manage.py migrate    → muestra LOCAL/SERVER y la URL, y pide confirmar
#   python manage.py runserver  → muestra LOCAL/SERVER y la URL, y abre el navegador
# Funciona con python, python3 y los alias py, pym, pyr.
# Para saltarse el aviso: DJ_NO_GUARD=1 python manage.py ...
# ==============================================================================

dj_banner() {  # $1=destino $2=url $3=accion
  local color=$'\e[1;32m' etiqueta="LOCAL"
  if [[ $1 == server ]]; then color=$'\e[1;33m'; etiqueta="SERVER (Railway)"; fi
  [[ $1 == sqlite ]] && { color=$'\e[1;36m'; etiqueta="SQLITE"; }
  print -P ""
  print "${color}┌─ $3 ─ Base de datos: ${etiqueta}"$'\e[0m'
  print "${color}└─ $2"$'\e[0m'
  print ""
}

dj_abrir_navegador() {  # $1=url, espera a que el servidor responda y abre una ventana
  local url=$1
  (
    for _ in {1..60}; do
      if curl -s -o /dev/null --max-time 1 "$url"; then
        if command -v firefox >/dev/null; then firefox --new-window "$url"
        else xdg-open "$url"; fi
        exit 0
      fi
      sleep 0.5
    done
  ) >/dev/null 2>&1 &!
}

dj_python_guard() {
  local bin=$1; shift
  local manage=$1 sub=$2
  if [[ -n $DJ_NO_GUARD || ( $manage != manage.py && $manage != */manage.py ) || ( $sub != migrate && $sub != runserver ) ]]; then
    command $bin "$@"; return
  fi

  local info destino url
  info=$(db url "${manage:h}" 2>/dev/null)
  destino=${info%%$'\t'*}; url=${${info#*$'\t'}%%$'\t'*}
  [[ -z $destino ]] && { destino=sqlite; url="sin DATABASE_URL"; }

  if [[ $sub == migrate ]]; then
    dj_banner "$destino" "$url" "MIGRATE"
    local r
    if [[ $destino == server ]]; then
      read "r?⚠️  Vas a migrar la base de PRODUCCIÓN. Escribe 'si' para continuar: "
      [[ ${r:l} == (si|sí) ]] || { print "Cancelado."; return 1; }
    else
      read "r?¿Continuar con migrate? [S/n] "
      [[ -z $r || ${r:l} == (s|si|sí|y|yes) ]] || { print "Cancelado."; return 1; }
    fi
    command $bin "$@"; return
  fi

  # runserver: dirección = primer argumento que no empiece con "-" después de runserver
  dj_banner "$destino" "$url" "RUNSERVER"
  local addr="127.0.0.1:8000" a
  for a in "${@:3}"; do
    [[ $a == -* ]] && continue
    addr=$a; break
  done
  [[ $addr == <-> ]] && addr="127.0.0.1:$addr"          # solo puerto
  [[ $addr != *:* ]] && addr="$addr:8000"               # solo host
  addr=${addr/#0.0.0.0/127.0.0.1}; addr=${addr/#0:/127.0.0.1:}
  dj_abrir_navegador "http://$addr/"
  command $bin "$@"
}

python()  { dj_python_guard python "$@"; }
python3() { dj_python_guard python3 "$@"; }
