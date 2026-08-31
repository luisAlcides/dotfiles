#!/usr/bin/env bash
# ==============================================================================
#  install-theme.sh — Replica el aspecto del escritorio en un Ubuntu limpio
# ==============================================================================
#  Deja la maquina destino con exactamente la misma apariencia que la de origen:
#
#    GTK            WhiteSur-Light      (con libadwaita para apps GTK4)
#    GNOME Shell    WhiteSur-Light      (via extension user-theme)
#    Bordes/WM      WhiteSur-Dark
#    Iconos         WhiteSur
#    Cursor         Bibata-Original-Classic  (en Mint viene en mint-cursor-themes;
#                                             en Ubuntu se baja del upstream)
#    Fuentes        Inter 10 / Ubuntu Medium 10 / Monospace 11, escala 1.25
#    Modo color     prefer-dark
#    Fondo          theme/background.jpg
#    Extensiones    gsconnect, appindicatorsupport, user-theme, appmenu-is-back
#
#  NO toca zsh / kitty / starship / neovim: de eso se encarga install3.sh.
#  Ejecutar como usuario normal (pide sudo cuando hace falta), NO con sudo.
# ==============================================================================

set -euo pipefail

GREEN='\033[0;32m'; BLUE='\033[0;34m'; CYAN='\033[0;36m'
YELLOW='\033[1;33m'; RED='\033[0;31m'; NC='\033[0m'; BOLD='\033[1m'

info()    { echo -e "${CYAN}${BOLD}[INFO]${NC} $1"; }
success() { echo -e "${GREEN}${BOLD}[OK]${NC} $1"; }
warn()    { echo -e "${YELLOW}${BOLD}[AVISO]${NC} $1"; }
error()   { echo -e "${RED}${BOLD}[ERROR]${NC} $1" >&2; }

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
THEME_DIR="$SCRIPT_DIR/theme"
BUILD_DIR="${TMPDIR:-/tmp}/dotfiles-theme-build"

echo -e "${BLUE}${BOLD}=====================================================================${NC}"
echo -e "${BLUE}${BOLD}   Replicando el tema del escritorio (WhiteSur + Bibata + GNOME)      ${NC}"
echo -e "${BLUE}${BOLD}=====================================================================${NC}"

# ------------------------------------------------------------------------------
# 0. Comprobaciones previas
# ------------------------------------------------------------------------------
if [ "$(id -u)" -eq 0 ]; then
    error "No ejecutes este script con sudo. Los temas van en tu \$HOME."
    exit 1
fi

if [ ! -d "$THEME_DIR" ]; then
    error "Falta la carpeta 'theme/' junto al script. Clona el repo completo."
    exit 1
fi

if ! command -v gsettings >/dev/null 2>&1; then
    error "No encuentro gsettings. Este script es para un escritorio GNOME."
    exit 1
fi

info "Pidiendo sudo por adelantado..."
sudo -v

mkdir -p "$BUILD_DIR"

# ------------------------------------------------------------------------------
# 1. Dependencias de sistema
# ------------------------------------------------------------------------------
info "Actualizando indices de paquetes..."
sudo apt update -y

info "Instalando dependencias (build de WhiteSur, fuentes y extensiones)..."
sudo apt install -y \
    git curl wget unzip tar \
    sassc libglib2.0-dev-bin libxml2-utils \
    imagemagick dialog \
    dconf-cli \
    gnome-tweaks \
    gnome-shell-extension-manager \
    gnome-shell-extensions \
    gnome-shell-extension-gsconnect \
    fonts-inter \
    fonts-ubuntu

success "Dependencias instaladas."

# ------------------------------------------------------------------------------
# 2. Tema GTK WhiteSur
# ------------------------------------------------------------------------------
# install.sh sin argumentos genera las 12 variantes que hay en la maquina de
# origen: Light/Dark x normal/solid x normal/hdpi/xhdpi.
# --libadwaita enlaza ~/.config/gtk-4.0 para que las apps GTK4 tambien lo usen.
info "Instalando el tema GTK WhiteSur..."
rm -rf "$BUILD_DIR/WhiteSur-gtk-theme"
git clone --depth=1 https://github.com/vinceliuice/WhiteSur-gtk-theme.git \
    "$BUILD_DIR/WhiteSur-gtk-theme"
(
    cd "$BUILD_DIR/WhiteSur-gtk-theme"
    ./install.sh
    ./install.sh --libadwaita
)
success "Tema GTK WhiteSur instalado en ~/.themes"

# ------------------------------------------------------------------------------
# 3. Iconos WhiteSur
# ------------------------------------------------------------------------------
# En la maquina de origen los iconos estan tanto en ~/.local/share/icons como en
# ~/.icons, asi que se instalan en los dos sitios.
info "Instalando el tema de iconos WhiteSur (tarda un rato, son ~100 MB)..."
rm -rf "$BUILD_DIR/WhiteSur-icon-theme"
git clone --depth=1 https://github.com/vinceliuice/WhiteSur-icon-theme.git \
    "$BUILD_DIR/WhiteSur-icon-theme"
(
    cd "$BUILD_DIR/WhiteSur-icon-theme"
    ./install.sh -d "$HOME/.local/share/icons"
    ./install.sh -d "$HOME/.icons"
)
success "Iconos WhiteSur instalados."

# ------------------------------------------------------------------------------
# 4. Cursores
# ------------------------------------------------------------------------------
info "Instalando los cursores WhiteSur..."
rm -rf "$BUILD_DIR/WhiteSur-cursors"
git clone --depth=1 https://github.com/vinceliuice/WhiteSur-cursors.git \
    "$BUILD_DIR/WhiteSur-cursors"
( cd "$BUILD_DIR/WhiteSur-cursors" && ./install.sh )

# Bibata-Original-Classic es el cursor realmente activo. En Linux Mint llega con
# el paquete mint-cursor-themes, que no existe en Ubuntu: se baja del upstream.
if [ -d /usr/share/icons/Bibata-Original-Classic ] || \
   [ -d "$HOME/.local/share/icons/Bibata-Original-Classic" ]; then
    info "Bibata-Original-Classic ya esta presente. Se omite la descarga."
else
    info "Instalando el cursor Bibata-Original-Classic..."
    BIBATA_TARBALL="$BUILD_DIR/Bibata-Original-Classic.tar.xz"
    BIBATA_URL=$(curl -fsSL https://api.github.com/repos/ful1e5/Bibata_Cursor/releases/latest \
        | grep -o 'https://[^"]*Bibata-Original-Classic\.tar\.xz' | head -n1 || true)
    # Si la API de GitHub falla o cambia el nombre del asset, se usa un pin conocido.
    BIBATA_URL=${BIBATA_URL:-https://github.com/ful1e5/Bibata_Cursor/releases/download/v2.0.7/Bibata-Original-Classic.tar.xz}

    if curl -fL --retry 3 -o "$BIBATA_TARBALL" "$BIBATA_URL"; then
        mkdir -p "$HOME/.local/share/icons"
        tar -xJf "$BIBATA_TARBALL" -C "$HOME/.local/share/icons"
        success "Cursor Bibata-Original-Classic instalado."
    else
        warn "No se pudo descargar Bibata desde $BIBATA_URL"
        warn "El resto del tema se aplica igual; el cursor quedara en el de por defecto."
    fi
fi

# El cache de iconos hace que GNOME vea los temas nuevos sin reiniciar sesion.
info "Refrescando caches de iconos y fuentes..."
for d in "$HOME/.local/share/icons"/*/ "$HOME/.icons"/*/; do
    [ -f "${d}index.theme" ] && gtk-update-icon-cache -f -q "$d" 2>/dev/null || true
done
fc-cache -f >/dev/null

# ------------------------------------------------------------------------------
# 5. Extensiones de GNOME Shell
# ------------------------------------------------------------------------------
# gsconnect viene del paquete de Ubuntu (mismo UUID y trae sus ficheros de
# systemd y dbus). Las otras dos van versionadas en el repo:
#   - appmenu-is-back  no esta empaquetada en Ubuntu.
#   - appindicatorsupport@rgcjonas.gmail.com  es la version upstream; el paquete
#     de Ubuntu instala el mismo codigo pero con otro UUID
#     (ubuntu-appindicators@ubuntu.com), que no coincidiria con la lista de
#     extensiones activas de la maquina de origen.
info "Desplegando las extensiones versionadas en el repo..."
EXT_DIR="$HOME/.local/share/gnome-shell/extensions"
mkdir -p "$EXT_DIR"
for ext in appmenu-is-back@fthx appindicatorsupport@rgcjonas.gmail.com; do
    rm -rf "${EXT_DIR:?}/$ext"
    cp -r "$THEME_DIR/extensions/$ext" "$EXT_DIR/"
    info "  - $ext"
done

# El esquema de gsettings de appindicator hay que compilarlo para que la
# extension pueda leer sus ajustes.
if [ -d "$EXT_DIR/appindicatorsupport@rgcjonas.gmail.com/schemas" ]; then
    glib-compile-schemas "$EXT_DIR/appindicatorsupport@rgcjonas.gmail.com/schemas" || \
        warn "No se pudo compilar el esquema de appindicator."
fi
success "Extensiones desplegadas."

# ------------------------------------------------------------------------------
# 6. Ficheros de configuracion GTK
# ------------------------------------------------------------------------------
# GTK3 en claro y GTK4 en oscuro: asi esta en la maquina de origen.
info "Desplegando settings.ini de GTK3 y GTK4..."
mkdir -p "$HOME/.config/gtk-3.0" "$HOME/.config/gtk-4.0"
cp "$THEME_DIR/gtk-3.0/settings.ini" "$HOME/.config/gtk-3.0/settings.ini"
cp "$THEME_DIR/gtk-4.0/settings.ini" "$HOME/.config/gtk-4.0/settings.ini"

# ------------------------------------------------------------------------------
# 7. Fondo de pantalla
# ------------------------------------------------------------------------------
info "Copiando el fondo de pantalla..."
cp "$THEME_DIR/background.jpg" "$HOME/.config/background"

# ------------------------------------------------------------------------------
# 8. Ajustes de GNOME (gsettings)
# ------------------------------------------------------------------------------
info "Aplicando los ajustes de GNOME..."

# --- Apariencia ---
gsettings set org.gnome.desktop.interface gtk-theme 'WhiteSur-Light'
gsettings set org.gnome.desktop.interface icon-theme 'WhiteSur'
gsettings set org.gnome.desktop.interface cursor-theme 'Bibata-Original-Classic'
gsettings set org.gnome.desktop.interface cursor-size 24
gsettings set org.gnome.desktop.interface color-scheme 'prefer-dark'
gsettings set org.gnome.desktop.wm.preferences theme 'WhiteSur-Dark'

# --- Fuentes ---
gsettings set org.gnome.desktop.interface font-name 'Inter 10'
gsettings set org.gnome.desktop.interface document-font-name 'Cantarell 11'
gsettings set org.gnome.desktop.interface monospace-font-name 'Monospace 11'
gsettings set org.gnome.desktop.interface font-antialiasing 'grayscale'
gsettings set org.gnome.desktop.interface font-hinting 'slight'
gsettings set org.gnome.desktop.interface text-scaling-factor 1.25
gsettings set org.gnome.desktop.wm.preferences titlebar-font 'Ubuntu Medium 10'
gsettings set org.gnome.desktop.wm.preferences titlebar-uses-system-font false

# --- Ventanas y escritorio ---
gsettings set org.gnome.desktop.wm.preferences button-layout ':minimize,maximize,close'
gsettings set org.gnome.desktop.wm.preferences num-workspaces 4
gsettings set org.gnome.mutter dynamic-workspaces false
gsettings set org.gnome.desktop.interface enable-hot-corners true
gsettings set org.gnome.desktop.interface toolbar-icons-size 'large'
gsettings set org.gnome.desktop.interface show-battery-percentage false

# --- Reloj ---
gsettings set org.gnome.desktop.interface clock-format '12h'
gsettings set org.gnome.desktop.interface clock-show-date false
gsettings set org.gnome.desktop.interface clock-show-seconds false
gsettings set org.gnome.desktop.interface clock-show-weekday false

# --- Fondo ---
gsettings set org.gnome.desktop.background picture-uri "file://$HOME/.config/background"
gsettings set org.gnome.desktop.background picture-uri-dark "file://$HOME/.config/background"
gsettings set org.gnome.desktop.background picture-options 'zoom'
gsettings set org.gnome.desktop.background primary-color '#1f1f28'
gsettings set org.gnome.desktop.background secondary-color '#5789ca'
gsettings set org.gnome.desktop.background show-desktop-icons false
gsettings set org.gnome.desktop.screensaver picture-uri "file://$HOME/.config/background" 2>/dev/null || true

# --- Extensiones ---
# Esta lista es la de la maquina de origen. Ojo: al fijarla se desactivan las
# extensiones que Ubuntu trae activas por defecto (ubuntu-dock y
# ubuntu-appindicators); es intencionado, la maquina de origen no las lleva.
gsettings set org.gnome.shell enabled-extensions \
    "['gsconnect@andyholmes.github.io', 'appindicatorsupport@rgcjonas.gmail.com', 'user-theme@gnome-shell-extensions.gcampax.github.com', 'appmenu-is-back@fthx']"
gsettings set org.gnome.shell disabled-extensions "['live-lockscreen@nick-redwill']"

# El tema del shell solo se puede fijar si el esquema de user-theme ya existe.
if gsettings list-schemas | grep -q '^org.gnome.shell.extensions.user-theme$'; then
    gsettings set org.gnome.shell.extensions.user-theme name 'WhiteSur-Light'
    success "Tema del shell fijado a WhiteSur-Light."
else
    warn "El esquema de user-theme aun no esta registrado."
    warn "Tras reiniciar sesion, ejecuta:"
    warn "  gsettings set org.gnome.shell.extensions.user-theme name 'WhiteSur-Light'"
fi

success "Ajustes de GNOME aplicados."

# ------------------------------------------------------------------------------
# 9. Limpieza
# ------------------------------------------------------------------------------
info "Limpiando archivos temporales de compilacion..."
rm -rf "$BUILD_DIR"

echo -e "${BLUE}${BOLD}=====================================================================${NC}"
success "Tema replicado."
echo
info "Cierra sesion y vuelve a entrar para que GNOME Shell cargue el tema y las"
info "extensiones. Con Xorg basta Alt+F2 y escribir 'r'; en Wayland hay que"
info "cerrar sesion de verdad."
echo
info "Este script solo cubre el escritorio. Para la terminal (zsh, kitty,"
info "starship, neovim) ejecuta despues:  ./install3.sh"
echo -e "${BLUE}${BOLD}=====================================================================${NC}"
