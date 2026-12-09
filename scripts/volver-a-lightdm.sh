#!/usr/bin/env bash
# Revierte el cambio: vuelve a LightDM y quita la personalización de GDM.
#   Uso:  sudo bash ~/volver-a-lightdm.sh
set -euo pipefail
[ "$(id -u)" -eq 0 ] || { echo "Ejecútalo con sudo."; exit 1; }

echo "/usr/sbin/lightdm" > /etc/X11/default-display-manager
echo "lightdm shared/default-x-display-manager select lightdm" | debconf-set-selections
systemctl disable gdm3.service >/dev/null 2>&1 || true
rm -f /etc/systemd/system/display-manager.service
ln -sf /usr/lib/systemd/system/lightdm.service /etc/systemd/system/display-manager.service
systemctl daemon-reload
systemctl enable lightdm.service >/dev/null 2>&1 || true

rm -f /etc/dconf/db/gdm.d/10-personalizado
dconf update

echo "Revertido a LightDM: $(readlink -f /etc/systemd/system/display-manager.service)"
echo "Reinicia para aplicarlo."
