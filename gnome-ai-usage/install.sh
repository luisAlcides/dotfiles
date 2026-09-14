#!/usr/bin/env bash
# Instala la extensión AI Usage en GNOME Shell.
set -euo pipefail

UUID="ai-usage@heracle.local"
SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/extension"
DEST="$HOME/.local/share/gnome-shell/extensions/$UUID"

if ! command -v gnome-extensions >/dev/null 2>&1; then
    echo "error: esto necesita GNOME Shell (no se encontró gnome-extensions)" >&2
    exit 1
fi

echo "==> Instalando en $DEST"
rm -rf "$DEST"
mkdir -p "$DEST"
cp -r "$SRC"/. "$DEST"/

echo "==> Habilitando $UUID"
gnome-extensions enable "$UUID" 2>/dev/null || \
    echo "    (aún no la ve GNOME: se habilitará tras reiniciar la sesión)"

if [ "${XDG_SESSION_TYPE:-}" = "wayland" ]; then
    echo
    echo "Estás en Wayland, así que GNOME Shell no puede recargarse en caliente."
    echo "Cierra sesión y vuelve a entrar, y después:"
    echo "    gnome-extensions enable $UUID"
else
    echo
    echo "Reinicia GNOME Shell con Alt+F2, escribe 'r' y pulsa Enter."
fi

echo
echo "Para ver los errores de la extensión:"
echo "    journalctl -f -o cat /usr/bin/gnome-shell | grep -i ai-usage"
