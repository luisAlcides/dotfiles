#!/usr/bin/env bash
# Instala el respaldo diario a OneDrive (script + timer de systemd) y la
# extensión de GNOME que muestra en la barra qué se está subiendo.
# Requisitos: rclone con un remote llamado "onedrive", jq y notify-send.
set -euo pipefail

UUID="respaldo-onedrive@heracle.local"
SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

for c in rclone jq notify-send; do
    command -v "$c" >/dev/null 2>&1 || { echo "error: falta $c" >&2; exit 1; }
done
rclone listremotes | grep -qx 'onedrive:' || \
    echo "aviso: no existe el remote 'onedrive:' (créalo con: rclone config)"

echo "==> Script en ~/.local/bin/respaldo-onedrive"
install -Dm755 "$SRC/bin/respaldo-onedrive" "$HOME/.local/bin/respaldo-onedrive"

echo "==> Timer de systemd (diario 16:00)"
mkdir -p "$HOME/.config/systemd/user"
cp "$SRC"/systemd/respaldo-onedrive.{service,timer} "$HOME/.config/systemd/user/"
systemctl --user daemon-reload
systemctl --user enable --now respaldo-onedrive.timer

echo "==> Extensión $UUID"
DEST="$HOME/.local/share/gnome-shell/extensions/$UUID"
rm -rf "$DEST"; mkdir -p "$DEST"; cp -r "$SRC"/extension/. "$DEST"/
gnome-extensions enable "$UUID" 2>/dev/null || \
    echo "    (GNOME la verá tras cerrar sesión y volver a entrar)"

echo
echo "Listo. Respaldar ahora: respaldo-onedrive   ·   Simular: respaldo-onedrive --dry-run"
