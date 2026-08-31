#!/usr/bin/env bash
# Instala el montaje de OneDrive con rclone y su indicador de barra superior.
#
# No toca ~/.config/rclone/rclone.conf: ese lo creas tú con `rclone config`
# (ver examples/rclone.conf.example).

set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SYSTEMD_DIR="$HOME/.config/systemd/user"
RC_ENV="$HOME/.config/rclone/rc.env"
MOUNT_POINT="$HOME/OneDrive"

info() { printf '\033[1;34m::\033[0m %s\n' "$1"; }
warn() { printf '\033[1;33m!!\033[0m %s\n' "$1"; }

# --- requisitos ---------------------------------------------------------

command -v rclone >/dev/null || {
  echo "Falta rclone. Instálalo con: sudo apt install rclone"; exit 1; }

python3 - <<'PY' || { echo "Faltan las librerías GTK del indicador. Instala:
  sudo apt install python3-gi gir1.2-ayatanaappindicator3-0.1"; exit 1; }
import gi
gi.require_version("Gtk", "3.0")
gi.require_version("AyatanaAppIndicator3", "0.1")
gi.require_version("Notify", "0.7")
PY

if ! rclone listremotes 2>/dev/null | grep -q '^onedrive:'; then
  warn "No existe el remote 'onedrive:'. Créalo con: rclone config"
  warn "Lee examples/rclone.conf.example: en cuentas de empresa es fácil"
  warn "elegir el drive equivocado."
  exit 1
fi

# --- credenciales de la API local ---------------------------------------

if [[ -f "$RC_ENV" ]]; then
  info "Ya existe $RC_ENV, se conserva."
else
  info "Generando credenciales para la API local de rclone…"
  mkdir -p "$(dirname "$RC_ENV")"
  RCPASS="$(head -c 24 /dev/urandom | base64 | tr -d '/+=' | head -c 24)"
  printf 'RCLONE_RC_USER=%s\nRCLONE_RC_PASS=%s\n' "$USER" "$RCPASS" > "$RC_ENV"
  chmod 600 "$RC_ENV"
fi

# --- servicios ----------------------------------------------------------

info "Instalando servicios de usuario…"
mkdir -p "$SYSTEMD_DIR" "$MOUNT_POINT" "$HOME/.cache/rclone"

cp "$PROJECT_DIR/systemd/rclone-onedrive.service" "$SYSTEMD_DIR/"
sed "s|__PROJECT_DIR__|$PROJECT_DIR|g" \
    "$PROJECT_DIR/systemd/rclone-onedrive-indicator.service" \
    > "$SYSTEMD_DIR/rclone-onedrive-indicator.service"

systemctl --user daemon-reload
systemctl --user enable --now rclone-onedrive.service
systemctl --user enable --now rclone-onedrive-indicator.service

# --- aliases ------------------------------------------------------------

SOURCE_LINE="source \"$PROJECT_DIR/aliases.zsh\""
if grep -qF "$SOURCE_LINE" "$HOME/.zshrc" 2>/dev/null; then
  info "Los aliases ya estaban en ~/.zshrc."
else
  info "Añadiendo los aliases a ~/.zshrc…"
  printf '\n# ============ OneDrive vía rclone ============\n%s\n' \
      "$SOURCE_LINE" >> "$HOME/.zshrc"
fi

# --- comprobacion -------------------------------------------------------

info "Listo. Comprobando el montaje…"
sleep 3
if systemctl --user is-active --quiet rclone-onedrive.service; then
  info "OneDrive montado en $MOUNT_POINT"
  python3 "$PROJECT_DIR/src/odsync.py" || true
else
  warn "El montaje no arrancó. Revisa: systemctl --user status rclone-onedrive"
fi

echo
echo "Abre una terminal nueva para tener los aliases (od, odsync, odpause…)."
