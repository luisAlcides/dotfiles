# ==============================================================================
# rfotos — visor/renombrador de fotos en terminal (kitty/sixel/chafa)
# Portado y ampliado desde la versión de PowerShell: panel lateral con info,
# plantillas con fecha EXIF, acompañantes (Live Photos), papelera, subcarpetas,
# deshacer (en sesión y entre sesiones), simulación y log CSV.
#   rfotos --help
# ==============================================================================

zmodload -F zsh/stat b:zstat 2>/dev/null
zmodload zsh/datetime 2>/dev/null

typeset -ga _RFOTOS_EXT_IMG=(jpg jpeg png gif webp bmp tiff tif avif heic heif)
typeset -ga _RFOTOS_EXT_VID=(mov mp4 m4v)

_rfotos_ayuda() {
    print -r -- "rfotos — ver y renombrar fotos desde la terminal

Uso: rfotos [opciones] [carpeta]

Opciones:
  -r, --recurse         incluir subcarpetas
  --orden CRITERIO      nombre (por defecto) | fecha (modificación) | captura (EXIF)
  --inverso             invertir el orden
  -p, --pendientes      saltar las fotos ya renombradas según el registro
  -n, --dry-run         simular: muestra lo que haría sin tocar nada
  --deshacer            revertir la última sesión registrada en la carpeta
  --formato F           forzar salida de chafa: kitty | sixels | iterm | symbols
  --plain               igual que --formato symbols
  --sin-acompanantes    no arrastrar archivos con el mismo nombre (.MOV, .AAE…)
  --sin-videos          no listar vídeos (.mov, .mp4, .m4v)
  -h, --help            esta ayuda

En el visor, escribe el nombre nuevo (sin extensión) y pulsa Enter:
  Enter vacío           saltar a la siguiente
  nombre                renombrar; si ya existe se numera: nombre-02, nombre-03…
  carpeta/nombre        mover a una subcarpeta de la raíz (carpeta/ conserva el nombre)
  {fecha} {hora} {orig} plantillas: fecha y hora de captura, nombre original
  =texto                nombre literal (para llamar a una foto «q», «:x»…)

Comandos:
  :b  anterior          :z  deshacer lo último      :r  repetir el último nombre
  :d  a la papelera     :N  ir a la foto número N   :o  abrir en el visor
  :?  ayuda             :q  salir                   (q, b, z y r solos también valen)

Teclas: Ctrl+O abrir · Tab completar · ↑/↓ nombres usados · RePág/AvPág anterior/siguiente
        Esc o Ctrl+U borrar la línea · Ctrl+L redibujar

El registro queda en <carpeta>/rfotos-log.csv (solo se crea si hay cambios)."
}

# ------------------------------------------------------------------ utilidades

_rfotos_sanitizar() {
    local n="$1"
    n=${n//[[:cntrl:]]/ }
    n=${n//[\\:\*\?\"\<\>\|]/-}
    n=${n//[[:space:]]##/ }
    n=${n//-##/-}
    n=${n[1,120]}
    n=${n##[[:space:].-]##}
    n=${n%%[[:space:].-]##}
    REPLY=$n
}

_rfotos_tam() {
    integer b=$1
    if (( b >= 1073741824 )); then printf -v REPLY '%.1f GB' $(( b / 1073741824.0 ))
    elif (( b >= 1048576 )); then printf -v REPLY '%.1f MB' $(( b / 1048576.0 ))
    elif (( b >= 1024 )); then printf -v REPLY '%d KB' $(( b / 1024 ))
    else printf -v REPLY '%d B' $b
    fi
}

_rfotos_ocupado() {
    local -a ex; ex=("$1/$2".*(N))
    (( ${#ex} )) && return 0
    [[ -e "$1/$2" || -n $RF_RESERVA[$1/$2] ]]
}

# Único esquema de numeración: base, base-02, base-03…
_rfotos_libre() {
    local dir=$1 base=$2
    integer n=2
    REPLY=$base
    while _rfotos_ocupado "$dir" "$REPLY"; do
        printf -v REPLY '%s-%02d' "$base" $n
        (( n++ ))
    done
}

# Archivos con el mismo nombre base que no son fotos de la lista (Live Photo
# .MOV, .AAE, RAW, .xmp…): se renombran, mueven y borran junto con la foto.
_rfotos_companeros() {
    reply=()
    (( RF_ACOMP )) || return 0
    local f=$1 x
    local -a c; c=("${f:r}".*(N.))
    for x in "${c[@]}"; do
        [[ $x == "$f" || -n $RF_ITEMS[$x] ]] && continue
        reply+=("$x")
    done
}

# _rfotos_mover_grupo origen destino → reply=(pares "origen\x1fdestino")
_rfotos_mover_grupo() {
    local f=$1 dst=$2 x s d par
    integer largo=${#${f:r}}
    local -a pares hechos
    pares=("$f"$'\x1f'"$dst")
    _rfotos_companeros "$f"
    for x in "${reply[@]}"; do
        pares+=("$x"$'\x1f'"${dst:r}${x[largo+1,-1]}")
    done
    if (( ! RF_SIMULAR )); then
        for par in "${pares[@]}"; do
            s=${par%%$'\x1f'*} d=${par#*$'\x1f'}
            if [[ ! -e $d ]] && command mv -n -- "$s" "$d" 2>/dev/null && [[ -e $d && ! -e $s ]]; then
                hechos+=("$par")
            else
                for par in "${(@Oa)hechos}"; do
                    command mv -n -- "${par#*$'\x1f'}" "${par%%$'\x1f'*}" 2>/dev/null
                done
                reply=()
                return 1
            fi
        done
    fi
    reply=("${pares[@]}")
}

# _rfotos_destino archivo nombre → RF_DDIR y RF_DBASE (o REPLY con el error)
_rfotos_destino() {
    local f=$1 nombre=$2
    RF_DDIR=${f:h} RF_DBASE=""
    if [[ $nombre == */* ]]; then
        if [[ $nombre == /* ]]; then
            REPLY="La carpeta debe ser relativa a la raíz."; return 1
        fi
        local -a comps; comps=("${(@s:/:)nombre}")
        local base=$comps[-1] d=$RF_RAIZ c
        comps[-1]=()
        for c in "${comps[@]}"; do
            _rfotos_sanitizar "$c"
            if [[ -z $REPLY || $c == (.|..) ]]; then
                REPLY="Nombre de carpeta no válido."; return 1
            fi
            d+=/$REPLY
        done
        RF_DDIR=$d
        if [[ -z $base ]]; then RF_DBASE=${f:t:r}; return 0; fi
        nombre=$base
    fi
    _rfotos_sanitizar "$nombre"
    if [[ -z $REPLY ]]; then
        REPLY="Ese nombre no deja ningún carácter válido."; return 1
    fi
    RF_DBASE=$REPLY
}

_rfotos_expandir() {
    local t=$1 f=$2
    t=${t//\{fecha\}/$RF_M[fecha]}
    t=${t//\{hora\}/$RF_M[hora]}
    t=${t//\{orig\}/${f:t:r}}
    REPLY=$t
}

# ---------------------------------------------------------------------- log

_rfotos_log() {
    (( RF_SIMULAR )) && return 0
    local fecha; strftime -s fecha '%Y-%m-%d %H:%M:%S' $EPOCHSECONDS
    if [[ ! -f $RF_LOG ]]; then
        print -r -- '"Fecha","Accion","Original","Nuevo"' > "$RF_LOG" || return 1
    fi
    if (( ! RF_SESION )); then
        RF_SESION=1
        printf '"%s","SESION","",""\n' "$fecha" >> "$RF_LOG"
    fi
    printf '"%s","%s","%s","%s"\n' "$fecha" "$1" "${2//\"/\"\"}" "${3//\"/\"\"}" >> "$RF_LOG"
}

# Lee el log y deja en RF_L_* solo los cambios vigentes (los deshechos se anulan).
_rfotos_leer_log() {
    RF_L_SES=() RF_L_ACC=() RF_L_ORIG=() RF_L_NUEVO=() RF_L_FECHA=()
    [[ -r $RF_LOG ]] || return 1
    local linea sep='","' acc o n fecha
    local -a c
    integer ses=0 k
    while IFS= read -r linea; do
        linea=${linea%$'\r'}
        [[ $linea == \"*\" ]] || continue
        linea=${linea[2,-2]}
        c=("${(@ps:$sep:)linea}")
        (( ${#c} >= 4 )) || continue
        fecha=$c[1] acc=$c[2] o=${c[3]//\"\"/\"} n=${c[4]//\"\"/\"}
        case $acc in
            SESION) (( ses++ )) ;;
            RENOMBRAR|MOVER|ACOMP|BORRAR)
                RF_L_SES+=($ses) RF_L_ACC+=($acc) RF_L_ORIG+=("$o") RF_L_NUEVO+=("$n") RF_L_FECHA+=("$fecha") ;;
            DESHACER)
                for (( k = ${#RF_L_ACC}; k >= 1; k-- )); do
                    if [[ $RF_L_ACC[k] != BORRAR && $RF_L_NUEVO[k] == "$o" && $RF_L_ORIG[k] == "$n" ]]; then
                        RF_L_SES[k]=() RF_L_ACC[k]=() RF_L_ORIG[k]=() RF_L_NUEVO[k]=() RF_L_FECHA[k]=()
                        break
                    fi
                done ;;
            RESTAURAR)
                for (( k = ${#RF_L_ACC}; k >= 1; k-- )); do
                    if [[ $RF_L_ACC[k] == BORRAR && $RF_L_ORIG[k] == "$n" ]]; then
                        RF_L_SES[k]=() RF_L_ACC[k]=() RF_L_ORIG[k]=() RF_L_NUEVO[k]=() RF_L_FECHA[k]=()
                        break
                    fi
                done ;;
        esac
    done < "$RF_LOG"
    return 0
}

# ------------------------------------------------------------------ papelera

# Manda un archivo a la papelera y devuelve en REPLY su URI (para restaurarlo).
_rfotos_a_papelera() {
    local f=$1 uri orig
    local -A antes
    gio trash --list 2>/dev/null | while IFS=$'\t' read -r uri orig; do
        [[ $orig == "$f" ]] && antes[$uri]=1
    done
    gio trash -- "$f" 2>/dev/null || return 1
    [[ -e $f ]] && return 1
    REPLY=""
    gio trash --list 2>/dev/null | while IFS=$'\t' read -r uri orig; do
        [[ $orig == "$f" && -z $antes[$uri] ]] && REPLY=$uri
    done
    return 0
}

_rfotos_restaurar() {
    local f=$1 uri=$2
    [[ -n $uri && ! -e $f ]] || return 1
    gio trash --restore "$uri" 2>/dev/null
    [[ -e $f ]]
}

# -------------------------------------------------------------- vista previa

_rfotos_necesita_conversion() {
    case ${1:e:l} in
        heic|heif) [[ -z $RF_HEIC_OK ]] ;;
        mov|mp4|m4v) return 0 ;;
        *) return 1 ;;
    esac
}

_rfotos_ruta_cache() {
    local f=$1 ext=jpg suma
    local -A h
    zstat -H h -- "$f" 2>/dev/null
    suma=$(print -rn -- "$f|$h[mtime]|$h[size]" | md5sum)
    [[ ${f:e:l} == hei[cf] && $RF_HEIC_TOOL == thumb ]] && ext=png
    REPLY=$RF_CACHE/${suma%% *}.$ext
}

# Genera la miniatura en caché. Se usa también en segundo plano para la foto
# siguiente, así que escribe a un temporal y usa un candado por archivo.
_rfotos_generar_vista() {
    local src=$1 dst=$2
    [[ -s $dst ]] && return 0
    if ! command mkdir "$dst.lock" 2>/dev/null; then
        integer t=0
        while [[ -d $dst.lock ]] && (( t++ < 200 )); do sleep 0.1; done
        [[ -s $dst ]] && return 0
    fi
    local tmp="${dst:r}.tmp$RANDOM.${dst:e}"
    case ${src:e:l} in
        heic|heif)
            case $RF_HEIC_TOOL in
                thumb) heif-thumbnailer -p -s 1600 "$src" "$tmp" ;;
                convert)
                    heif-convert -q 85 "$src" "$tmp"
                    # con varias imágenes dentro, heif-convert numera las salidas
                    [[ -s $tmp ]] || command mv -f -- "${tmp:r}-1.${tmp:e}" "$tmp"
                    command rm -f -- "${tmp:r}"-<->".${tmp:e}"(N) ;;
                magick) magick "$src" -resize '1600x1600>' "$tmp" ;;
                exif)
                    # último recurso: la vista previa JPEG incrustada por la cámara
                    exiftool -b -PreviewImage "$src" > "$tmp"
                    [[ -s $tmp ]] || exiftool -b -JpgFromRaw "$src" > "$tmp" ;;
            esac ;;
        *)
            if (( $+commands[ffmpegthumbnailer] )); then
                ffmpegthumbnailer -i "$src" -o "$tmp" -s 1280 -c jpeg -q 8
            elif (( $+commands[ffmpeg] )); then
                ffmpeg -y -loglevel error -ss 1 -i "$src" -frames:v 1 -vf 'scale=1280:-2' "$tmp"
            fi ;;
    esac
    [[ -s $tmp ]] && command mv -f -- "$tmp" "$dst"
    command rm -f -- "$tmp"
    command rmdir "$dst.lock" 2>/dev/null
    [[ -s $dst ]]
}

# REPLY = ruta que puede pintar chafa (el archivo o su miniatura), o vacío.
_rfotos_previsualizacion() {
    local f=$1
    if ! _rfotos_necesita_conversion "$f"; then REPLY=$f; return; fi
    _rfotos_ruta_cache "$f"
    local dst=$REPLY
    [[ -s $dst ]] || _rfotos_generar_vista "$f" "$dst" &>/dev/null
    [[ -s $dst ]] && REPLY=$dst || REPLY=""
}

_rfotos_precargar() {
    local f=$1
    _rfotos_necesita_conversion "$f" || return 0
    _rfotos_ruta_cache "$f"
    [[ -s $REPLY ]] && return 0
    ( _rfotos_generar_vista "$f" "$REPLY" &>/dev/null & )
}

# ------------------------------------------------------------------ metadatos

_rfotos_meta() {
    local f=$1
    [[ $RF_M[ruta] == "$f" ]] && return 0
    RF_M=(ruta "$f")
    local -A h
    zstat -H h -- "$f" 2>/dev/null
    _rfotos_tam ${h[size]:-0}; RF_M[tam]=$REPLY
    local m
    strftime -s m '%Y-%m-%d %H:%M' ${h[mtime]:-0}; RF_M[modif]=$m
    strftime -s m '%Y-%m-%d' ${h[mtime]:-0}; RF_M[fecha]=$m
    strftime -s m '%H-%M-%S' ${h[mtime]:-0}; RF_M[hora]=$m
    (( RF_EXIF )) || return 0
    local linea k v d1="" d2="" d3="" cap
    local pat='[12][0-9][0-9][0-9]:[0-9][0-9]:[0-9][0-9] [0-9][0-9]:[0-9][0-9]:[0-9][0-9]*'
    exiftool -S -c '%.5f' -DateTimeOriginal -CreationDate -CreateDate -ImageSize -Model -GPSPosition "$f" 2>/dev/null |
    while IFS= read -r linea; do
        k=${linea%%: *} v=${linea#*: }
        case $k in
            DateTimeOriginal) [[ $v == ${~pat} ]] && d1=$v ;;
            CreationDate) [[ $v == ${~pat} ]] && d2=$v ;;
            CreateDate) [[ $v == ${~pat} ]] && d3=$v ;;
            ImageSize) RF_M[dim]=$v ;;
            Model) RF_M[camara]=$v ;;
            GPSPosition) RF_M[gps]=$v ;;
        esac
    done
    cap=${d1:-${d2:-$d3}}
    if [[ -n $cap ]]; then
        RF_M[fecha]="${cap[1,4]}-${cap[6,7]}-${cap[9,10]}"
        RF_M[hora]="${cap[12,13]}-${cap[15,16]}-${cap[18,19]}"
        RF_M[captura]="$RF_M[fecha] ${cap[12,19]}"
    fi
}

# -------------------------------------------------------------------- listado

# Rellena «archivos» (del llamador) según raíz, recursión, tipos y orden.
_rfotos_listar() {
    local -a exts=($_RFOTOS_EXT_IMG)
    (( videos )) && exts+=($_RFOTOS_EXT_VID)
    local pat="(${(j:|:)exts})" x
    if (( recurse )); then
        archivos=("$raiz"/**/*.(#i)${~pat}(N.))
    else
        archivos=("$raiz"/*.(#i)${~pat}(N.))
    fi

    # un vídeo con el mismo nombre que una foto es su Live Photo: va de acompañante
    if (( videos && RF_ACOMP )); then
        local -A fotos
        local -a limpio
        for x in "${archivos[@]}"; do
            [[ ${x:e:l} == (mov|mp4|m4v) ]] || fotos[${x:r}]=1
        done
        for x in "${archivos[@]}"; do
            [[ ${x:e:l} == (mov|mp4|m4v) && -n $fotos[${x:r}] ]] && continue
            limpio+=("$x")
        done
        archivos=("${limpio[@]}")
    fi
    (( ${#archivos} )) || return 0

    local -a claves
    local -A h
    case $orden in
        nombre) archivos=("${(@oin)archivos}") ;;
        fecha)
            for x in "${archivos[@]}"; do
                zstat -H h -- "$x" 2>/dev/null
                claves+=("${(l:12::0:)h[mtime]}"$'\t'"$x")
            done
            claves=("${(@o)claves}")
            archivos=("${(@)claves#*$'\t'}") ;;
        captura)
            print "Leyendo fechas de captura de ${#archivos} archivos…"
            local -A cap
            local d1 d2 d3 dir nom d m
            local dpat='[12][0-9][0-9][0-9]:[0-9][0-9]:[0-9][0-9] *'
            print -rl -- "${archivos[@]}" |
            exiftool -q -f -T -DateTimeOriginal -CreationDate -CreateDate -Directory -FileName -@ - 2>/dev/null |
            while IFS=$'\t' read -r d1 d2 d3 dir nom; do
                for d in "$d1" "$d2" "$d3"; do
                    if [[ $d == ${~dpat} ]]; then cap[$dir/$nom]=${d[1,19]}; break; fi
                done
            done
            for x in "${archivos[@]}"; do
                d=$cap[$x]
                if [[ -z $d ]]; then
                    zstat -H h -- "$x" 2>/dev/null
                    strftime -s d '%Y:%m:%d %H:%M:%S' ${h[mtime]:-0}
                fi
                claves+=("$d"$'\t'"$x")
            done
            claves=("${(@o)claves}")
            archivos=("${(@)claves#*$'\t'}") ;;
    esac
    (( inverso )) && archivos=("${(@Oa)archivos}")
    return 0
}

# -------------------------------------------------------------------- entrada

_rfotos_panel() {
    printf '\033[%d;%dH\033[%sm%s\033[0m\033[K' $1 $RF_COL $2 "${3[1,RF_W]}"
}

# _rfotos_leer_entrada fila fila_msg [texto_inicial]
# Editor de una línea. Devuelve RF_ACCION (texto|abrir|redibujar|anterior|
# siguiente) y RF_TEXTO con lo escrito.
_rfotos_leer_entrada() {
    local fila=$1 fila_msg=$2 buf="$3" ch seq guardado="" pre x
    integer cur=${#buf} hpos=0 pintar=1 w=$(( RF_W - 4 )) off
    local -a m
    RF_ACCION=texto RF_TEXTO=""
    while true; do
        if (( pintar )); then
            off=0
            (( cur > w )) && off=$(( cur - w ))
            printf '\033[%d;%dH\033[33m > \033[0m%s\033[K\033[%d;%dH' \
                $fila $RF_COL "${buf[off+1,off+w]}" $fila $(( RF_COL + 3 + cur - off ))
            pintar=0
        fi
        if ! IFS= read -rs -t 0.25 -k1 ch; then
            if (( RF_RESIZE )); then RF_ACCION=redibujar; RF_TEXTO=$buf; return; fi
            continue
        fi
        pintar=1
        case $ch in
            $'\r'|$'\n') RF_TEXTO=$buf; return ;;
            $'\x0f') RF_ACCION=abrir; RF_TEXTO=$buf; return ;;
            $'\x0c') RF_ACCION=redibujar; RF_TEXTO=$buf; return ;;
            $'\x7f'|$'\b')
                if (( cur > 0 )); then buf="${buf[1,cur-1]}${buf[cur+1,-1]}"; (( cur-- )); fi ;;
            $'\x04') buf="${buf[1,cur]}${buf[cur+2,-1]}" ;;
            $'\x01') cur=0 ;;
            $'\x05') cur=${#buf} ;;
            $'\x15') buf="" cur=0 ;;
            $'\x0b') buf=${buf[1,cur]} ;;
            $'\x17')
                pre=${buf[1,cur]}
                pre=${pre%%[[:space:]]#}
                pre=${pre%%[^[:space:]]#}
                buf="$pre${buf[cur+1,-1]}"; cur=${#pre} ;;
            $'\t')
                m=(${(M)RF_CANDIDATOS:#(#i)${(b)buf}*})
                if (( ${#m} == 1 )); then
                    buf=$m[1]; cur=${#buf}
                    _rfotos_panel $fila_msg 90 ""
                elif (( ${#m} > 1 )); then
                    pre=$m[1]
                    for x in "${m[@]}"; do
                        while [[ ${x:l} != ${(b)${pre:l}}* ]]; do pre=${pre[1,-2]}; done
                    done
                    if (( ${#pre} > ${#buf} )); then buf=$pre; cur=${#buf}; fi
                    _rfotos_panel $fila_msg 90 " ${(j:  :)m}"
                fi ;;
            $'\x1b')
                seq=""
                if IFS= read -rs -t 0.05 -k1 ch; then
                    if [[ $ch == '[' ]]; then
                        # secuencia CSI completa: parámetros + byte final
                        while IFS= read -rs -t 0.05 -k1 ch; do
                            seq+=$ch
                            [[ $ch == [@-~] ]] && break
                        done
                    elif [[ $ch == 'O' ]]; then
                        IFS= read -rs -t 0.05 -k1 seq
                    fi
                    case $seq in
                        D) (( cur > 0 )) && (( cur-- )) ;;
                        C) (( cur < ${#buf} )) && (( cur++ )) ;;
                        H|1\~|7\~) cur=0 ;;
                        F|4\~|8\~) cur=${#buf} ;;
                        3\~) buf="${buf[1,cur]}${buf[cur+2,-1]}" ;;
                        A)
                            if (( hpos < ${#RF_NOMBRES} )); then
                                (( hpos == 0 )) && guardado=$buf
                                (( hpos++ ))
                                buf=$RF_NOMBRES[-hpos]; cur=${#buf}
                            fi ;;
                        B)
                            if (( hpos > 0 )); then
                                (( hpos-- ))
                                if (( hpos == 0 )); then buf=$guardado; else buf=$RF_NOMBRES[-hpos]; fi
                                cur=${#buf}
                            fi ;;
                        5\~) RF_ACCION=anterior; return ;;
                        6\~) RF_ACCION=siguiente; return ;;
                    esac
                else
                    buf="" cur=0
                fi ;;
            *)
                if [[ $ch != [[:cntrl:]] ]]; then
                    buf="${buf[1,cur]}$ch${buf[cur+1,-1]}"
                    (( cur++ ))
                fi ;;
        esac
    done
}

# -------------------------------------------------------------------- pantalla

# Pinta imagen y panel de la foto actual. Usa las variables de _rfotos_cuerpo
# y deja fila_prompt / fila_msg.
_rfotos_dibujar() {
    local tam; tam=$(command stty size </dev/tty 2>/dev/null)
    [[ $tam == <->\ <-> ]] || tam="24 80"
    integer lines=${tam% *} cols=${tam#* } k nivel
    integer img_w=$(( cols * 45 / 100 )) img_h=$(( lines - 1 ))
    (( img_w < 20 )) && img_w=20
    (( img_h < 8 )) && img_h=8
    RF_COL=$(( img_w + 4 ))
    RF_W=$(( cols - RF_COL ))
    (( RF_W < 24 )) && RF_W=24

    printf '\033[2J\033[H'
    _rfotos_meta "$f"
    if _rfotos_necesita_conversion "$f"; then
        _rfotos_ruta_cache "$f"
        [[ -s $REPLY ]] || printf '\033[90m  Preparando vista previa…\033[0m\033[H'
    fi
    _rfotos_previsualizacion "$f"
    printf '\033[2K'
    if [[ -n $REPLY ]]; then
        chafa $RF_CHAFA --animate=off --size="${img_w}x${img_h}" "$REPLY" 2>/dev/null ||
            printf '\033[90m  (no se pudo mostrar la imagen)\033[0m'
    else
        printf '\033[90m  (sin vista previa para %s: instala\n   libheif-examples o ffmpegthumbnailer)\033[0m' "${f:e:u}"
    fi

    local carpeta=${${f:h}#$raiz} junto="" x cuenta=""
    integer largo=${#${f:r}} pct=$(( 100 * idx / total ))
    _rfotos_companeros "$f"
    for x in "${reply[@]}"; do junto+=" ${x[largo+1,-1]}"; done
    (( RF_N_REN )) && cuenta+="  ✔ $RF_N_REN"
    (( RF_N_DEL )) && cuenta+="  ✖ $RF_N_DEL"
    integer bw=$(( RF_W - 2 )); (( bw > 40 )) && bw=40
    integer lleno=$(( bw * idx / total ))
    local regla=${(l:RF_W::─:):-}
    local barra="${(l:lleno::█:):-}${(l:bw-lleno::░:):-}"
    local titulo=" Nuevo nombre (sin extensión):"
    (( RF_SIMULAR )) && titulo=" [SIMULACIÓN] Nuevo nombre:"

    local -a L C
    for nivel in 0 1 2; do
        L=() C=()
        L+=("$regla") C+=(36)
        L+=(" [$idx/$total]  ${pct}%$cuenta") C+=(36)
        L+=(" $barra") C+=(36)
        L+=("$regla") C+=(36)
        (( nivel < 2 )) && { L+=("") C+=(0) }
        L+=(" Archivo : ${f:t}") C+=(37)
        [[ -n $carpeta ]] && { L+=(" Carpeta : $carpeta") C+=(90) }
        L+=(" Tamaño  : $RF_M[tam]${RF_M[dim]:+ · $RF_M[dim]}") C+=(90)
        [[ -n $RF_M[captura] ]] && { L+=(" Captura : $RF_M[captura]") C+=(90) }
        if (( nivel < 2 )); then
            L+=(" Modif.  : $RF_M[modif]") C+=(90)
            [[ -n $RF_M[camara] ]] && { L+=(" Cámara  : $RF_M[camara]") C+=(90) }
            [[ -n $RF_M[gps] ]] && { L+=(" GPS     : $RF_M[gps]") C+=(90) }
        fi
        [[ -n $junto ]] && { L+=(" Junto a :$junto") C+=(35) }
        [[ -n $plan[$idx] ]] && { L+=(" Plan    : ${plan[$idx]#$raiz/}") C+=(33) }
        L+=("") C+=(0)
        if (( nivel == 0 )); then
            L+=(" Enter saltar   :b anterior   :q salir") C+=(90)
            L+=(" :d papelera    :N ir a nº    :? ayuda") C+=(90)
            L+=(" Ctrl+O abrir   Tab completar") C+=(90)
        else
            L+=(" :? ayuda   :q salir") C+=(90)
        fi
        (( ${#h_tipo} )) && { L+=(" :z deshacer (${#h_tipo})") C+=(90) }
        [[ -n $ultimo_base ]] && { L+=(" :r repetir «$ultimo_base»") C+=(35) }
        L+=("") C+=(0)
        L+=("$titulo") C+=(33)
        (( ${#L} + 3 <= lines )) && break
    done
    for (( k = 1; k <= ${#L} && k <= lines - 2; k++ )); do
        _rfotos_panel $k $C[k] "$L[k]"
    done
    fila_prompt=$(( ${#L} + 1 ))
    (( fila_prompt > lines - 1 )) && fila_prompt=$(( lines - 1 ))
    fila_msg=$(( fila_prompt + 2 ))
    (( fila_msg > lines )) && fila_msg=$lines
}

_rfotos_pantalla_ayuda() {
    printf '\033[2J\033[H'
    _rfotos_ayuda
    printf '\n\033[90m(pulsa una tecla para volver)\033[0m'
    local ch
    while ! read -rs -t 0.5 -k1 ch; do :; done
    # descarta el resto si la tecla era una secuencia de escape
    while read -rs -t 0.02 -k1 ch; do :; done
}

# -------------------------------------------------------- deshacer por sesión

_rfotos_deshacer_sesion() {
    if ! _rfotos_leer_log; then
        print "❌ No hay registro en: $RF_RAIZ"
        return 1
    fi
    integer n=${#RF_L_ACC} k ok=0 mal=0
    if (( n == 0 )); then
        print "ℹ️  No hay cambios que deshacer en: $RF_RAIZ"
        return 0
    fi
    local ses=$RF_L_SES[n] r o s
    local -a sel
    for (( k = n; k >= 1; k-- )); do
        [[ $RF_L_SES[k] == "$ses" ]] && sel+=($k)
    done
    print "Sesión del $RF_L_FECHA[$sel[-1]] — ${#sel} cambio(s) por revertir:"
    for k in $sel[1,12]; do
        if [[ $RF_L_ACC[k] == BORRAR ]]; then
            print -r -- "  ✖ $RF_L_ORIG[k]  (restaurar de la papelera)"
        else
            print -r -- "  $RF_L_NUEVO[k]  →  $RF_L_ORIG[k]"
        fi
    done
    (( ${#sel} > 12 )) && print "  … y $(( ${#sel} - 12 )) más"
    if (( RF_SIMULAR )); then
        print "(simulación: no se cambió nada)"
        return 0
    fi
    read -k1 "r?¿Revertir? [s/N] "
    print
    if [[ $r != [sSyY] ]]; then
        print "Cancelado."
        return 0
    fi
    RF_SESION=1   # las filas DESHACER no abren una sesión nueva
    for k in $sel; do
        o=$RF_RAIZ/$RF_L_ORIG[k]
        if [[ $RF_L_ACC[k] == BORRAR ]]; then
            if _rfotos_restaurar "$o" "$RF_L_NUEVO[k]"; then
                _rfotos_log RESTAURAR "" "$RF_L_ORIG[k]"; (( ok++ ))
            else
                (( mal++ )); print -r -- "  ⚠️  No se pudo restaurar: $RF_L_ORIG[k]"
            fi
        else
            s=$RF_RAIZ/$RF_L_NUEVO[k]
            if [[ -e $s && ! -e $o ]] && command mkdir -p -- "${o:h}" &&
               command mv -n -- "$s" "$o" 2>/dev/null && [[ -e $o && ! -e $s ]]; then
                _rfotos_log DESHACER "$RF_L_NUEVO[k]" "$RF_L_ORIG[k]"; (( ok++ ))
            else
                (( mal++ )); print -r -- "  ⚠️  No se pudo revertir: $RF_L_NUEVO[k]"
            fi
        fi
    done
    if (( mal )); then
        print "↩️  Revertidos: $ok. Sin revertir: $mal."
    else
        print "↩️  Revertidos: $ok."
    fi
}

# ---------------------------------------------------------------------- cuerpo

_rfotos_cuerpo() {
    emulate -L zsh
    setopt extendedglob localtraps

    local raiz="" orden=nombre formato=""
    integer recurse=0 inverso=0 pendientes=0 deshacer=0 videos=1
    typeset -g RF_SIMULAR=0 RF_ACOMP=1
    while (( $# )); do
        case $1 in
            -h|--help|--ayuda) _rfotos_ayuda; return 0 ;;
            -r|--recurse|--recursivo) recurse=1 ;;
            --plain|--no-sixel) formato=symbols ;;
            --formato) shift; formato=$1 ;;
            --formato=*) formato=${1#*=} ;;
            --orden) shift; orden=$1 ;;
            --orden=*) orden=${1#*=} ;;
            --inverso) inverso=1 ;;
            -p|--pendientes) pendientes=1 ;;
            -n|--dry-run|--simular) RF_SIMULAR=1 ;;
            --deshacer) deshacer=1 ;;
            --sin-acompanantes|--sin-acompañantes) RF_ACOMP=0 ;;
            --sin-videos) videos=0 ;;
            -*) print "Opción desconocida: $1 (prueba rfotos --help)"; return 1 ;;
            *) raiz=$1 ;;
        esac
        shift
    done
    if [[ $orden != (nombre|fecha|captura) ]]; then
        print "❌ Orden no válido: $orden (nombre, fecha o captura)"
        return 1
    fi
    [[ -z $raiz ]] && raiz=.
    if [[ ! -d $raiz ]]; then
        print "❌ No existe la carpeta: $raiz"
        return 1
    fi
    raiz=${raiz:A}

    typeset -g RF_RAIZ=$raiz RF_LOG=$raiz/rfotos-log.csv
    typeset -g RF_SESION=0 RF_N_REN=0 RF_N_DEL=0 RF_RESIZE=0 RF_ALT=0 RF_COL=1 RF_W=40
    typeset -g RF_ACCION="" RF_TEXTO="" RF_DDIR="" RF_DBASE="" RF_HEIC_OK="" RF_HEIC_TOOL="" RF_EXIF=0
    typeset -g RF_CACHE=${XDG_CACHE_HOME:-$HOME/.cache}/rfotos
    typeset -gA RF_ITEMS RF_RESERVA RF_M
    typeset -ga RF_NOMBRES RF_CHAFA RF_RESUMEN
    typeset -gaU RF_CANDIDATOS
    typeset -ga RF_L_SES RF_L_ACC RF_L_ORIG RF_L_NUEVO RF_L_FECHA
    RF_ITEMS=() RF_RESERVA=() RF_M=() RF_NOMBRES=() RF_CHAFA=() RF_RESUMEN=() RF_CANDIDATOS=()

    if (( deshacer )); then
        _rfotos_deshacer_sesion
        return
    fi

    if [[ ! -t 0 || ! -t 1 ]]; then
        print "❌ rfotos necesita una terminal interactiva."
        return 1
    fi
    if (( ! $+commands[chafa] )); then
        print "⚠️  'chafa' no está instalado (sudo apt install chafa)."
        return 1
    fi
    (( $+commands[exiftool] )) && RF_EXIF=1
    if [[ $orden == captura ]] && (( ! RF_EXIF )); then
        print "⚠️  Sin exiftool no hay fecha de captura; se ordena por fecha de modificación."
        orden=fecha
    fi

    # sin --formato, chafa detecta solo lo que soporta el terminal
    [[ -n $formato ]] && RF_CHAFA=(--format=$formato)
    chafa --version 2>/dev/null | grep -qiE 'Loaders:.*(HEIC|HEIF)' && RF_HEIC_OK=1
    if (( $+commands[heif-thumbnailer] )); then RF_HEIC_TOOL=thumb
    elif (( $+commands[heif-convert] )); then RF_HEIC_TOOL=convert
    elif (( $+commands[magick] )); then RF_HEIC_TOOL=magick
    elif (( RF_EXIF )); then RF_HEIC_TOOL=exif
    fi
    command mkdir -p -- "$RF_CACHE" 2>/dev/null
    # limpia miniaturas viejas y candados huérfanos
    command rm -rf -- "$RF_CACHE"/*(Nm+30) "$RF_CACHE"/*.lock(N/mh+1) "$RF_CACHE"/*.tmp*(N.mh+1)

    local -a archivos
    _rfotos_listar

    integer k
    local x
    _rfotos_leer_log
    for (( k = 1; k <= ${#RF_L_ACC}; k++ )); do
        [[ $RF_L_ACC[k] == (RENOMBRAR|MOVER) ]] || continue
        x=${RF_L_NUEVO[k]:r}
        RF_CANDIDATOS+=("${x%-[0-9][0-9]}")
    done
    if (( pendientes )); then
        local -A hechos
        local -a quedan
        for (( k = 1; k <= ${#RF_L_ACC}; k++ )); do
            [[ $RF_L_ACC[k] == (RENOMBRAR|MOVER) ]] && hechos[$raiz/$RF_L_NUEVO[k]]=1
        done
        for x in "${archivos[@]}"; do
            [[ -n $hechos[$x] ]] || quedan+=("$x")
        done
        if (( ${#archivos} && ! ${#quedan} )); then
            print "✅ No quedan fotos pendientes en: $raiz"
            return 0
        fi
        archivos=("${quedan[@]}")
    fi
    for x in "$raiz"/*(N/:t); do RF_CANDIDATOS+=("$x/"); done

    integer total=${#archivos}
    if (( total == 0 )); then
        print "❌ No se encontraron imágenes en: $raiz"
        return 1
    fi
    for x in "${archivos[@]}"; do RF_ITEMS[$x]=1; done

    trap 'RF_RESIZE=1' WINCH
    RF_ALT=1
    printf '\033[?1049h'

    # historial de deshacer (arrays paralelos)
    local -a h_tipo h_idx h_pares h_dirs h_prev
    local -A oculto plan
    local ultimo_base="" mensaje="" buffer_ini="" entrada plantilla f dst par s d
    integer idx=1 sentido=1 color=90 redibujar=1 fila_prompt=1 fila_msg=3 n hi es_lote
    local -a pares creados grupo

    while true; do
        while (( idx >= 1 && idx <= total )) && [[ -n $oculto[$idx] || ! -e $archivos[idx] ]]; do
            (( idx += sentido ))
        done
        if (( idx < 1 )); then
            idx=1 sentido=1
            mensaje="Ya estás en la primera."; color=36
            continue
        fi
        (( idx > total )) && break
        sentido=1
        f=$archivos[idx]

        if (( redibujar )); then
            RF_RESIZE=0
            _rfotos_dibujar
            for (( k = idx + 1; k <= total; k++ )); do
                [[ -z $oculto[$k] && -e $archivos[k] ]] || continue
                _rfotos_precargar "$archivos[k]"
                break
            done
        fi
        redibujar=1

        if [[ -n $mensaje ]]; then
            _rfotos_panel $fila_msg $color " $mensaje"
            mensaje=""
        fi
        _rfotos_leer_entrada $fila_prompt $fila_msg "$buffer_ini"
        buffer_ini=""
        case $RF_ACCION in
            redibujar) buffer_ini=$RF_TEXTO; continue ;;
            abrir) entrada=":o"; buffer_ini=$RF_TEXTO ;;
            anterior) entrada=":b" ;;
            siguiente) entrada="" ;;
            *) entrada=$RF_TEXTO ;;
        esac

        es_lote=0
        case $entrada in
            :q|q) break ;;
            :b|b) (( idx-- )); sentido=-1; continue ;;
            "") (( idx++ )); continue ;;
            :o)
                ( xdg-open "$f" &>/dev/null & )
                mensaje="Abierta en el visor."; color=36; redibujar=0
                continue ;;
            :\?|:h)
                _rfotos_pantalla_ayuda
                continue ;;
            :<->)
                n=${entrada#:}
                if (( n >= 1 && n <= total )); then
                    idx=$n
                else
                    mensaje="No existe la foto $n (hay $total)."; color=31; redibujar=0
                fi
                continue ;;
            :z|z)
                n=${#h_tipo}
                if (( n == 0 )); then
                    mensaje="No hay nada que deshacer."; color=36; redibujar=0
                    continue
                fi
                hi=$h_idx[n]
                pares=("${(@ps:\x1e:)h_pares[n]}")
                creados=(${(ps:\x1e:)h_dirs[n]})
                mensaje="" color=35
                if [[ $h_tipo[n] == MV ]]; then
                    if (( RF_SIMULAR )); then
                        [[ -n $plan[$hi] ]] && unset "RF_RESERVA[${plan[$hi]:r}]"
                        plan[$hi]=$h_prev[n]
                        [[ -n $plan[$hi] ]] && RF_RESERVA[${plan[$hi]:r}]=1
                        [[ -z $plan[$hi] ]] && unset "plan[$hi]"
                    else
                        for par in "${(@Oa)pares}"; do
                            s=${par%%$'\x1f'*} d=${par#*$'\x1f'}
                            if [[ -e $d && ! -e $s ]] && command mv -n -- "$d" "$s" 2>/dev/null && [[ -e $s ]]; then
                                _rfotos_log DESHACER "${d#$raiz/}" "${s#$raiz/}"
                            else
                                mensaje="No se pudo deshacer: ${d:t}"; color=31
                            fi
                        done
                        s=${pares[1]%%$'\x1f'*} d=${pares[1]#*$'\x1f'}
                        if [[ -e $s ]]; then
                            unset "RF_ITEMS[$d]"; RF_ITEMS[$s]=1
                            archivos[hi]=$s
                        fi
                        for d in "${creados[@]}"; do command rmdir -- "$d" 2>/dev/null; done
                    fi
                    (( RF_N_REN-- ))
                    [[ -z $mensaje ]] && mensaje="Deshecho: ${${pares[1]%%$'\x1f'*}:t}"
                else
                    if (( ! RF_SIMULAR )); then
                        for par in "${pares[@]}"; do
                            s=${par%%$'\x1f'*} d=${par#*$'\x1f'}
                            if _rfotos_restaurar "$s" "$d"; then
                                _rfotos_log RESTAURAR "" "${s#$raiz/}"
                            else
                                mensaje="No se pudo restaurar: ${s:t}"; color=31
                            fi
                        done
                    fi
                    unset "oculto[$hi]"
                    (( RF_N_DEL-- ))
                    [[ -z $mensaje ]] && mensaje="Restaurada: ${${pares[1]%%$'\x1f'*}:t}"
                fi
                h_tipo[n]=() h_idx[n]=() h_pares[n]=() h_dirs[n]=() h_prev[n]=()
                idx=$hi
                continue ;;
            :d)
                _rfotos_companeros "$f"
                grupo=("$f" "${reply[@]}")
                pares=()
                mensaje=""
                for s in "${grupo[@]}"; do
                    if (( RF_SIMULAR )); then
                        pares+=("$s"$'\x1f')
                    elif _rfotos_a_papelera "$s"; then
                        pares+=("$s"$'\x1f'"$REPLY")
                        _rfotos_log BORRAR "${s#$raiz/}" "$REPLY"
                    else
                        mensaje="No se pudo enviar a la papelera: ${s:t}"; color=31
                        break
                    fi
                done
                if (( ${#pares} == 0 )); then
                    redibujar=0
                    continue
                fi
                h_tipo+=(DEL) h_idx+=($idx) h_pares+=("${(pj:\x1e:)pares}") h_dirs+=("") h_prev+=("")
                oculto[$idx]=1
                (( RF_N_DEL++ ))
                [[ -z $mensaje ]] && { mensaje="A la papelera: ${f:t}"; color=35 }
                (( idx++ ))
                continue ;;
            :r|r)
                if [[ -z $ultimo_base ]]; then
                    mensaje="Escribe un nombre primero para poder repetirlo."; color=36; redibujar=0
                    continue
                fi
                plantilla=$ultimo_base; es_lote=1 ;;
            :*)
                mensaje="Comando desconocido: $entrada (:? para ayuda)"; color=31; redibujar=0
                continue ;;
            \=*) plantilla=${entrada#\=} ;;
            *) plantilla=$entrada ;;
        esac

        # --- renombrar / mover ---
        _rfotos_meta "$f"
        _rfotos_expandir "$plantilla" "$f"
        if ! _rfotos_destino "$f" "$REPLY"; then
            mensaje=$REPLY; color=31; redibujar=0
            continue
        fi
        if (( ! es_lote )); then
            ultimo_base=$plantilla
            [[ $RF_NOMBRES[-1] == "$plantilla" ]] || RF_NOMBRES+=("$plantilla")
            RF_CANDIDATOS+=("$plantilla")
        fi
        if [[ "$RF_DDIR/$RF_DBASE.${f:e}" == "$f" ]]; then
            mensaje="El archivo ya tiene ese nombre."; color=36
            (( idx++ ))
            continue
        fi
        # en simulación, la reserva anterior de esta misma foto no cuenta
        (( RF_SIMULAR )) && [[ -n $plan[$idx] ]] && unset "RF_RESERVA[${plan[$idx]:r}]"
        _rfotos_libre "$RF_DDIR" "$RF_DBASE"
        dst="$RF_DDIR/$REPLY.${f:e}"

        creados=()
        if [[ ! -d $RF_DDIR ]]; then
            d=$RF_DDIR
            while [[ ! -d $d && $d == $raiz/* ]]; do creados+=("$d"); d=${d:h}; done
            if (( ! RF_SIMULAR )) && ! command mkdir -p -- "$RF_DDIR" 2>/dev/null; then
                mensaje="No se pudo crear la carpeta: ${RF_DDIR#$raiz/}"; color=31; redibujar=0
                continue
            fi
        fi
        if ! _rfotos_mover_grupo "$f" "$dst"; then
            for d in "${creados[@]}"; do command rmdir -- "$d" 2>/dev/null; done
            (( RF_SIMULAR )) && [[ -n $plan[$idx] ]] && RF_RESERVA[${plan[$idx]:r}]=1
            mensaje="Error al mover el archivo."; color=31; redibujar=0
            continue
        fi
        pares=("${reply[@]}")
        h_tipo+=(MV) h_idx+=($idx) h_pares+=("${(pj:\x1e:)pares}") h_dirs+=("${(pj:\x1e:)creados}") h_prev+=("$plan[$idx]")
        if (( RF_SIMULAR )); then
            plan[$idx]=$dst
            RF_RESERVA[${dst:r}]=1
        else
            k=0
            for par in "${pares[@]}"; do
                s=${par%%$'\x1f'*} d=${par#*$'\x1f'}
                if (( k++ )); then _rfotos_log ACOMP "${s#$raiz/}" "${d#$raiz/}"
                elif [[ ${s:h} == "${d:h}" ]]; then _rfotos_log RENOMBRAR "${s#$raiz/}" "${d#$raiz/}"
                else _rfotos_log MOVER "${s#$raiz/}" "${d#$raiz/}"
                fi
            done
            unset "RF_ITEMS[$f]"; RF_ITEMS[$dst]=1
            archivos[idx]=$dst
        fi
        (( ${#creados} )) && RF_CANDIDATOS+=("${RF_DDIR#$raiz/}/")
        (( RF_N_REN++ ))
        mensaje="✅ ${dst#$raiz/}"; color=32
        (( ${#pares} > 1 )) && mensaje+="  (+$(( ${#pares} - 1 )) acompañante/s)"
        (( idx++ ))
    done

    if (( RF_SIMULAR )); then
        RF_RESUMEN=("🧪 Simulación: no se cambió nada. Cambios que se harían:")
        for k in ${(kn)plan}; do
            RF_RESUMEN+=("   ${archivos[k]#$raiz/}  →  ${plan[$k]#$raiz/}")
        done
        for k in ${(kn)oculto}; do
            RF_RESUMEN+=("   ${archivos[k]#$raiz/}  →  papelera")
        done
        (( ${#RF_RESUMEN} == 1 )) && RF_RESUMEN=("🧪 Simulación: no se propuso ningún cambio.")
    else
        RF_RESUMEN=("🎉 Proceso finalizado. Renombradas: $RF_N_REN · A la papelera: $RF_N_DEL · Total: $total.")
    fi
    return 0
}

rfotos() {
    {
        _rfotos_cuerpo "$@"
    } always {
        if (( RF_ALT )); then
            printf '\033[0m\033[?1049l'
            if (( ${#RF_RESUMEN} )); then
                print -rl -- "${RF_RESUMEN[@]}"
            else
                print "⏹  Interrumpido. Renombradas: ${RF_N_REN:-0} · A la papelera: ${RF_N_DEL:-0}."
            fi
            (( RF_SESION )) && print "📝 Registro: $RF_LOG"
        fi
        unset -m 'RF_*'
    }
}

if (( $+functions[compdef] )); then
    _rfotos() {
        _arguments -s \
            '(-r --recurse)'{-r,--recurse}'[incluir subcarpetas]' \
            '--orden[criterio de orden]:orden:(nombre fecha captura)' \
            '--inverso[invertir el orden]' \
            '(-p --pendientes)'{-p,--pendientes}'[saltar las ya renombradas]' \
            '(-n --dry-run)'{-n,--dry-run}'[simular sin tocar nada]' \
            '--deshacer[revertir la última sesión]' \
            '--formato[formato de chafa]:formato:(kitty sixels iterm symbols)' \
            '--plain[usar solo símbolos]' \
            '--sin-acompanantes[no arrastrar archivos del mismo nombre]' \
            '--sin-videos[no listar vídeos]' \
            '(-h --help)'{-h,--help}'[mostrar ayuda]' \
            '*:carpeta:_files -/'
    }
    compdef _rfotos rfotos
fi
