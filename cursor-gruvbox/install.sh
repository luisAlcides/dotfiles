#!/usr/bin/env bash
# Genera e instala el tema de cursores Gruvbox-Arcoiris y lo activa en GNOME.
#
#   ./install.sh          tamaño 32 (por defecto)
#   ./install.sh 40       otro tamaño: 24, 32, 40, 48, 64 o 96
set -euo pipefail

TEMA="Gruvbox-Arcoiris"
TAMANO="${1:-32}"
AQUI="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEST="${XDG_DATA_HOME:-$HOME/.local/share}/icons"

python3 -c 'import PIL' 2>/dev/null || {
    echo "error: falta Pillow (sudo apt install python3-pil)" >&2; exit 1; }

echo "==> Generando $TEMA en $DEST"
rm -rf "${DEST:?}/$TEMA"
mkdir -p "$DEST"
python3 -I "$AQUI/generar.py" "$DEST"

# Algunas apps (Xwayland, Flatpak) solo miran ~/.icons
mkdir -p "$HOME/.icons"
ln -sfn "$DEST/$TEMA" "$HOME/.icons/$TEMA"

if command -v gsettings >/dev/null 2>&1; then
    echo "==> Activando en GNOME (tamaño $TAMANO)"
    # Pasar por Yaru obliga a GNOME a releer el tema si ya estaba puesto
    gsettings set org.gnome.desktop.interface cursor-theme Yaru
    sleep 0.3
    gsettings set org.gnome.desktop.interface cursor-theme "$TEMA"
    gsettings set org.gnome.desktop.interface cursor-size "$TAMANO"
fi
echo "Listo. Si alguna app sigue con el cursor viejo, ciérrala y ábrela de nuevo."
