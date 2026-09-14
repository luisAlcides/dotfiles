#!/bin/sh
# dir_rainbow.sh — pinta el path carpeta a carpeta con la paleta Kanagawa.
#
# Sustituye al módulo [directory] de starship (allí va disabled = true) y
# replica su comportamiento: truncation_length = 3 y truncate_to_repo = true.

TRUNC=3
SEP='#727169'    # gris para las barras
ROOT='#e6c384'   # ~ o raíz del repo, destacados

# Los colores se van rotando según la profundidad de la carpeta.
color_for() {
  case $(( $1 % 6 )) in
    0) printf '%s' '#7e9cd8' ;;  # azul
    1) printf '%s' '#957fb8' ;;  # violeta
    2) printf '%s' '#7aa89f' ;;  # aqua
    3) printf '%s' '#98bb6c' ;;  # verde
    4) printf '%s' '#ffa066' ;;  # naranja
    5) printf '%s' '#e46876' ;;  # rojo
  esac
}

# paint '#rrggbb' texto  ->  el texto en color verdadero
paint() {
  hex=${1#\#}
  r=$(printf '%d' "0x$(printf %s "$hex" | cut -c1-2)")
  g=$(printf '%d' "0x$(printf %s "$hex" | cut -c3-4)")
  b=$(printf '%d' "0x$(printf %s "$hex" | cut -c5-6)")
  printf '\033[1;38;2;%d;%d;%dm%s\033[0m' "$r" "$g" "$b" "$2"
}

# truncate_to_repo: dentro de un repo el path arranca en su raíz.
repo=$(git rev-parse --show-toplevel 2>/dev/null)
if [ -n "$repo" ] && [ "$repo" != "$HOME" ]; then
  prefix=$(basename "$repo")
  rest=${PWD#"$repo"}
  rest=${rest#/}
else
  case $PWD in
    "$HOME")   prefix='~' ; rest='' ;;
    "$HOME"/*) prefix='~' ; rest=${PWD#"$HOME"/} ;;
    /)         prefix='/' ; rest='' ;;
    *)         prefix=''  ; rest=${PWD#/} ;;
  esac
fi

out=''
[ -n "$prefix" ] && out=$(paint "$ROOT" "$prefix")

if [ -n "$rest" ]; then
  IFS='/'
  set -- $rest
  IFS=' '

  # truncation_length: se conservan las últimas TRUNC carpetas.
  skip=0
  [ $# -gt "$TRUNC" ] && skip=$(( $# - TRUNC ))
  [ "$skip" -gt 0 ] && out="$out$(paint "$SEP" '/…')"

  idx=0
  i=0
  for part in "$@"; do
    idx=$(( idx + 1 ))
    [ "$idx" -le "$skip" ] && continue
    out="$out$(paint "$SEP" '/')$(paint "$(color_for "$i")" "$part")"
    i=$(( i + 1 ))
  done
fi

printf '%s' "$out"
