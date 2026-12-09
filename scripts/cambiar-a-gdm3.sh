#!/usr/bin/env bash
# Cambia el gestor de sesión de LightDM a GDM3 y personaliza la pantalla
# de login para que combine con tu escritorio.
#
#   Uso:  sudo bash ~/cambiar-a-gdm3.sh
#   Deshacer:  sudo bash ~/volver-a-lightdm.sh
#
set -euo pipefail

USUARIO="heracle"
FONDO="/home/heracle/Pictures/asian-man-doing-his-morning-duties-clouded-memories-ud-1920x1080.jpg"
CURSOR="Bibata-Modern-Classic"
ICONOS="Pop"
FUENTE="Inter 11"
MENSAJE="Bienvenido"          # deja "" para no mostrar mensaje en el login

[ "$(id -u)" -eq 0 ] || { echo "Ejecútalo con sudo."; exit 1; }

log() { printf '\n\033[1;32m==>\033[0m %s\n' "$*"; }

# ── 0. Copia de seguridad ────────────────────────────────────
RESP="/root/backup-dm-$(date +%Y%m%d%H%M%S)"
mkdir -p "$RESP"
cp -a /etc/X11/default-display-manager "$RESP/" 2>/dev/null || true
systemctl is-enabled lightdm > "$RESP/lightdm.estado" 2>&1 || true
log "Copia de seguridad en $RESP"

# ── 1. Assets accesibles para el usuario gdm ─────────────────
# Tu home es drwxr-x---, gdm no puede leer nada de ahí dentro.
log "Copiando recursos a rutas del sistema"

if [ -f "$FONDO" ]; then
    install -D -m 0644 "$FONDO" /usr/share/backgrounds/gdm-fondo.jpg
    echo "   fondo  -> /usr/share/backgrounds/gdm-fondo.jpg"
else
    echo "   AVISO: no encuentro el fondo $FONDO"
fi

for tema in "$CURSOR" "$ICONOS"; do
    if [ ! -d "/usr/share/icons/$tema" ] && [ -d "/home/$USUARIO/.icons/$tema" ]; then
        cp -a "/home/$USUARIO/.icons/$tema" /usr/share/icons/
        chmod -R a+rX "/usr/share/icons/$tema"
        echo "   icono  -> /usr/share/icons/$tema"
    fi
done

# ── 2. Cambiar el gestor de sesión ───────────────────────────
log "Cambiando LightDM -> GDM3"
echo "/usr/sbin/gdm3" > /etc/X11/default-display-manager
echo "gdm3 shared/default-x-display-manager select gdm3" | debconf-set-selections
systemctl disable lightdm.service  >/dev/null 2>&1 || true
rm -f /etc/systemd/system/display-manager.service
ln -sf /usr/lib/systemd/system/gdm3.service /etc/systemd/system/display-manager.service
systemctl daemon-reload
systemctl enable gdm3.service >/dev/null 2>&1 || true
echo "   display-manager.service -> $(readlink -f /etc/systemd/system/display-manager.service)"

# ── 3. Personalización vía dconf (perfil de gdm) ─────────────
log "Aplicando personalización del login"
mkdir -p /etc/dconf/profile /etc/dconf/db/gdm.d

[ -f /etc/dconf/profile/gdm ] || cat > /etc/dconf/profile/gdm <<'EOF'
user-db:user
system-db:gdm
file-db:/usr/share/gdm/greeter-dconf-defaults
EOF

cat > /etc/dconf/db/gdm.d/10-personalizado <<EOF
[org/gnome/desktop/interface]
color-scheme='prefer-dark'
cursor-theme='$CURSOR'
icon-theme='$ICONOS'
font-name='$FUENTE'
clock-show-weekday=true
clock-show-seconds=false

[org/gnome/desktop/peripherals/touchpad]
tap-to-click=true
natural-scroll=true

[org/gnome/login-screen]
disable-user-list=false
enable-fingerprint-authentication=true
banner-message-enable=$( [ -n "$MENSAJE" ] && echo true || echo false )
banner-message-text='$MENSAJE'

[org/gnome/settings-daemon/plugins/power]
sleep-inactive-ac-timeout=0
sleep-inactive-ac-type='nothing'
EOF

dconf update
echo "   /etc/dconf/db/gdm.d/10-personalizado aplicado"

# ── 4. Herramienta para el fondo del login ───────────────────
# GNOME 46 no expone el fondo del login por dconf: vive dentro del
# gresource del tema. gdm-settings lo reescribe de forma segura
# y lo vuelve a aplicar tras cada actualización de gnome-shell.
if ! command -v gdm-settings >/dev/null 2>&1; then
    log "Instalando gdm-settings (para el fondo del login)"
    apt-get install -y gdm-settings || echo "   No se pudo instalar; hazlo luego a mano."
fi

log "Listo. Reinicia (o cierra sesión) para entrar por GDM."
cat <<'FIN'

   Después de reiniciar:
     1. Super+L debería bloquear ya.
     2. Para el fondo del login abre "Login Manager Settings" (gdm-settings),
        pestaña Appearance -> Background -> Image, y elige
        /usr/share/backgrounds/gdm-fondo.jpg
     3. Comprueba que quedó bien:  loginctl show-session $(loginctl list-sessions --no-legend | awk '$3=="heracle"{print $1}') -p Active

   Si algo va mal:  sudo bash ~/volver-a-lightdm.sh

FIN
