#!/usr/bin/env bash
# ==============================================================================
# Instalador de Configurador de Audio Bluetooth
# Optimiza la calidad de sonido en audífonos Bluetooth (PipeWire / WirePlumber)
# ==============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BIN_DIR="$HOME/.local/bin"
APP_DIR="$HOME/.local/share/applications"
ICON_DIR="$HOME/.local/share/icons/hicolor/scalable/apps"
WIREPLUMBER_DIR="$HOME/.config/wireplumber/wireplumber.conf.d"

info() { printf '\033[1;34m[INFO]\033[0m %s\n' "$1"; }
ok()   { printf '\033[1;32m[OK]\033[0m   %s\n' "$1"; }
warn() { printf '\033[1;33m[WARN]\033[0m %s\n' "$1"; }
err()  { printf '\033[1;31m[ERR]\033[0m  %s\n' "$1"; }

info "Iniciando instalación de Configurador de Audio Bluetooth..."

# 1. Comprobar dependencias
info "Verificando dependencias necesarias..."
MISSING_DEPS=()

command -v python3 >/dev/null 2>&1 || MISSING_DEPS+=("python3")
command -v wpctl >/dev/null 2>&1 || MISSING_DEPS+=("wireplumber")
command -v pw-dump >/dev/null 2>&1 || MISSING_DEPS+=("pipewire-bin")
command -v bluetoothctl >/dev/null 2>&1 || MISSING_DEPS+=("bluez")

if ! python3 -c "import gi; gi.require_version('Gtk', '4.0'); gi.require_version('Adw', '1')" >/dev/null 2>&1; then
    MISSING_DEPS+=("python3-gi gir1.2-adw-1 libadwaita-1-0")
fi

if [ ${#MISSING_DEPS[@]} -gt 0 ]; then
    warn "Faltan algunas dependencias recomendadas para la interfaz gráfica:"
    echo "  ${MISSING_DEPS[*]}"
    echo ""
    echo "Puedes instalarlas en Ubuntu / Debian con:"
    echo "  sudo apt update && sudo apt install -y python3-gi gir1.2-adw-1 libadwaita-1-0 wireplumber pipewire-audio libspa-0.2-bluetooth bluez"
    echo ""
    read -p "¿Deseas continuar con la instalación de los archivos de todos modos? (s/N): " -n 1 -r
    echo ""
    if [[ ! $REPLY =~ ^[Ss]$ ]]; then
        err "Instalación cancelada."
        exit 1
    fi
fi

# 2. Crear directorios necesarios
info "Creando directorios de usuario..."
mkdir -p "$BIN_DIR" "$APP_DIR" "$ICON_DIR" "$WIREPLUMBER_DIR"

# 3. Instalar ejecutable
info "Copiando ejecutable a $BIN_DIR/bluetooth-audio-fixer..."
cp "$SCRIPT_DIR/bin/bluetooth-audio-fixer" "$BIN_DIR/bluetooth-audio-fixer"
chmod +x "$BIN_DIR/bluetooth-audio-fixer"

# 4. Instalar icono
info "Instalando icono en $ICON_DIR/bluetooth-audio-fixer.svg..."
cp "$SCRIPT_DIR/icons/bluetooth-audio-fixer.svg" "$ICON_DIR/bluetooth-audio-fixer.svg"

# 5. Instalar acceso directo (.desktop) con rutas absolutas para máxima compatibilidad
info "Instalando acceso de escritorio en $APP_DIR/bluetooth-audio-fixer.desktop..."
cat <<EOF > "$APP_DIR/bluetooth-audio-fixer.desktop"
[Desktop Entry]
Name=Configurador de Audio Bluetooth
GenericName=Optimizador de Audio Bluetooth
Comment=Configura y optimiza audífonos Bluetooth a máxima fidelidad de sonido (A2DP / SBC-XQ / LDAC / aptX)
Exec=$BIN_DIR/bluetooth-audio-fixer
Icon=$ICON_DIR/bluetooth-audio-fixer.svg
Terminal=false
Type=Application
Categories=AudioVideo;Audio;Settings;
Keywords=bluetooth;audio;sound;headphones;audifonos;a2dp;pipewire;wireplumber;fix;calidad;hd;
StartupNotify=true
Actions=Optimize;

[Desktop Action Optimize]
Name=Optimizar Audio HD Ahora
Exec=$BIN_DIR/bluetooth-audio-fixer --fix
EOF
chmod +x "$APP_DIR/bluetooth-audio-fixer.desktop"

# 6. Instalar configuración persistente de WirePlumber
info "Instalando configuración de WirePlumber en $WIREPLUMBER_DIR/50-bluetooth.conf..."
cp "$SCRIPT_DIR/config/50-bluetooth.conf" "$WIREPLUMBER_DIR/50-bluetooth.conf"

# 7. Actualizar caches del entorno de escritorio
if command -v update-desktop-database >/dev/null 2>&1; then
    update-desktop-database "$APP_DIR" >/dev/null 2>&1 || true
fi
if command -v gtk-update-icon-cache >/dev/null 2>&1; then
    gtk-update-icon-cache -f -t "$HOME/.local/share/icons/hicolor" >/dev/null 2>&1 || true
fi

# 8. Comprobar PATH
if [[ ":$PATH:" != *":$BIN_DIR:"* ]]; then
    warn "Nota: Asegúrate de tener '$BIN_DIR' en tu PATH (en ~/.bashrc o ~/.zshrc):"
    echo '  export PATH="$HOME/.local/bin:$PATH"'
fi

ok "¡Instalación completada con éxito!"
echo ""
echo "La aplicación ya está disponible en tu lanzador de aplicaciones (Launcher) como:"
echo "  👉 'Configurador de Audio Bluetooth'"
echo ""
echo "También puedes usarla desde la terminal con:"
echo "  bluetooth-audio-fixer          # Abre la interfaz gráfica"
echo "  bluetooth-audio-fixer --fix    # Optimiza en segundo plano sin abrir ventana"
