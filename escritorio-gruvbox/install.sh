#!/usr/bin/env bash
# Instala toda la línea de diseño del escritorio (GNOME en Ubuntu):
#   tema GTK Gruvbox claro + barra superior, iconos Papercraft (Omarchy) en
#   Gruvbox, cursor Gruvbox-Arcoiris animado, kitty en Gruvbox oscuro con
#   JetBrainsMono Nerd Font, fondo de pantalla y atajos de teclado.
#
#   ./install.sh            todo
#   ./install.sh --sin-sudo  salta lo que necesita sudo (paquetes apt)
set -euo pipefail

AQUI="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DOTS="$(dirname "$AQUI")"
SIN_SUDO=0; [[ "${1:-}" == "--sin-sudo" ]] && SIN_SUDO=1

# Versión fija del tema GTK (la que está probada en GNOME 50)
GTK_REPO="https://github.com/Fausto-Korpsvart/Gruvbox-GTK-Theme.git"
GTK_COMMIT="578cd220b5ff6e86b078a6111d26bb20ec8c733f"
SRC_DIR="$HOME/.local/share/theme-src"
ICONOS="Omarchy-Papercraft-Gruvbox-Light"
FONDO="$HOME/Pictures/Wallpapers/minimal2-dunas.png"
paso() { printf '\n\033[1;33m==> %s\033[0m\n' "$*"; }

# 1. Paquetes ------------------------------------------------------------------
if (( ! SIN_SUDO )); then
    paso "Paquetes (sudo): sassc, git, kitty, Pillow, extensión User Themes"
    sudo apt-get install -y sassc git curl unzip kitty python3-pil \
        gnome-shell-extension-user-theme gnome-themes-extra gtk2-engines-murrine
fi

# 2. Tema GTK Gruvbox claro ------------------------------------------------------
paso "Tema GTK Gruvbox-Light (commit ${GTK_COMMIT:0:7})"
mkdir -p "$SRC_DIR"
if [ ! -d "$SRC_DIR/Gruvbox-GTK-Theme/.git" ]; then
    git clone --filter=blob:none "$GTK_REPO" "$SRC_DIR/Gruvbox-GTK-Theme"
fi
git -C "$SRC_DIR/Gruvbox-GTK-Theme" fetch -q origin "$GTK_COMMIT" 2>/dev/null || true
git -C "$SRC_DIR/Gruvbox-GTK-Theme" checkout -q "$GTK_COMMIT"
(cd "$SRC_DIR/Gruvbox-GTK-Theme/themes" && ./install.sh -c light)
# Barra superior oscura con letras crema (se reemplaza el bloque si ya estaba)
CSS_SHELL="$HOME/.themes/Gruvbox-Light/gnome-shell/gnome-shell.css"
sed -i '/>>> barra-superior/,/<<< barra-superior/d' "$CSS_SHELL"
cat "$AQUI/barra-superior.css" >> "$CSS_SHELL"

# 3. Iconos ----------------------------------------------------------------------
paso "Iconos $ICONOS"
mkdir -p "$HOME/.local/share/icons"
rm -rf "$HOME/.local/share/icons/$ICONOS"
cp -r "$AQUI/iconos/$ICONOS" "$HOME/.local/share/icons/"
gtk-update-icon-cache -q "$HOME/.local/share/icons/$ICONOS" 2>/dev/null || true

# 4. Cursor ----------------------------------------------------------------------
paso "Cursor Gruvbox-Arcoiris"
bash "$DOTS/cursor-gruvbox/install.sh" 32

# 5. Fuente de la terminal -------------------------------------------------------
if ! fc-list | grep -qi 'JetBrainsMono Nerd Font'; then
    paso "Fuente JetBrainsMono Nerd Font"
    tmp=$(mktemp -d)
    curl -fsSL -o "$tmp/f.zip" https://github.com/ryanoasis/nerd-fonts/releases/latest/download/JetBrainsMono.zip
    mkdir -p "$HOME/.local/share/fonts"
    unzip -qo "$tmp/f.zip" '*.ttf' -d "$HOME/.local/share/fonts"
    rm -rf "$tmp"; fc-cache -f >/dev/null
fi

# 6. Kitty -----------------------------------------------------------------------
paso "Kitty (Gruvbox oscuro)"
mkdir -p "$HOME/.config/kitty"
[ -f "$HOME/.config/kitty/kitty.conf" ] && cp "$HOME/.config/kitty/kitty.conf" "$HOME/.config/kitty/kitty.conf.antes"
cp -r "$DOTS/kitty/themes" "$HOME/.config/kitty/"
for f in kitty.conf current-theme.conf colors.conf startup.conf kitty-theme; do
    cp "$DOTS/kitty/$f" "$HOME/.config/kitty/"
done
echo gruvbox-dark > "$HOME/.config/kitty/.current-theme"
chmod +x "$HOME/.config/kitty/kitty-theme"
# Abrir siempre maximizada desde el lanzador
if [ -f /usr/share/applications/kitty.desktop ]; then
    mkdir -p "$HOME/.local/share/applications"
    sed 's#^Exec=kitty#Exec=kitty --start-as=maximized#' /usr/share/applications/kitty.desktop \
        > "$HOME/.local/share/applications/kitty.desktop"
fi

# 7. Fondo -----------------------------------------------------------------------
paso "Fondo de pantalla"
mkdir -p "$(dirname "$FONDO")"
cp "$AQUI/fondo/minimal2-dunas.png" "$FONDO"
gsettings set org.gnome.desktop.background picture-uri "file://$FONDO"
gsettings set org.gnome.desktop.background picture-uri-dark "file://$FONDO"
gsettings set org.gnome.desktop.background picture-options 'zoom'

# 8. Scripts para cambiar de tema y atajos ---------------------------------------
paso "Atajos: Super+Alt+O (Gruvbox) · Super+Alt+R (Yaru) · Super+Enter (kitty)"
install -Dm755 "$AQUI/bin/tema-omarchy"  "$HOME/.local/bin/tema-omarchy"
install -Dm755 "$AQUI/bin/tema-original" "$HOME/.local/bin/tema-original"

BASE=/org/gnome/settings-daemon/plugins/media-keys/custom-keybindings
atajo() {  # id nombre tecla comando
    local p="$BASE/$1/" k=org.gnome.settings-daemon.plugins.media-keys.custom-keybinding
    gsettings set "$k:$p" name "$2"
    gsettings set "$k:$p" binding "$3"
    gsettings set "$k:$p" command "$4"
    local lista; lista=$(gsettings get org.gnome.settings-daemon.plugins.media-keys custom-keybindings)
    if [[ "$lista" != *"'$p'"* ]]; then
        if [[ "$lista" == "@as []" || "$lista" == "[]" ]]; then lista="['$p']"
        else lista="${lista%]}, '$p']"; fi
        gsettings set org.gnome.settings-daemon.plugins.media-keys custom-keybindings "$lista"
    fi
}
atajo kitty         "Terminal kitty"      '<Super>Return' 'kitty --start-as=maximized'
atajo tema-omarchy  "Tema Gruvbox"        '<Super><Alt>o' "$HOME/.local/bin/tema-omarchy"
atajo tema-original "Tema original Yaru"  '<Super><Alt>r' "$HOME/.local/bin/tema-original"

# 9. Aplicar ---------------------------------------------------------------------
paso "Aplicando el tema"
gsettings set org.gnome.desktop.interface accent-color 'orange' 2>/dev/null || true
gnome-extensions enable user-theme@gnome-shell-extensions.gcampax.github.com 2>/dev/null || true
"$HOME/.local/bin/tema-omarchy"

cat <<'EOF'

Listo. Cierra sesión y vuelve a entrar para que la barra superior (User
Themes) y el cursor se apliquen en todas las apps.
  Super+Alt+O  → tema Gruvbox      Super+Alt+R → volver a Yaru
  kitty-theme  → cambiar el tema de la terminal
EOF
