#!/usr/bin/env bash
# Instala "Optimizador de Imagenes" para el usuario actual (sin sudo)
# y lo ancla al dock de GNOME.
set -euo pipefail

APPID="io.github.heracle.OptimizadorImagenes"
ORIGEN="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BIN="$HOME/.local/bin"
APPS="$HOME/.local/share/applications"
ICONOS="$HOME/.local/share/icons/hicolor"

echo "Instalando Optimizador de Imagenes"
echo "  desde: $ORIGEN"
echo

# ---------- 1. dependencias del sistema (para la interfaz) ----------
faltan=()
python3 -c "import gi" 2>/dev/null || faltan+=("python3-gi")
python3 -c "import gi;gi.require_version('Gtk','4.0')" 2>/dev/null || faltan+=("gir1.2-gtk-4.0")
python3 -c "import gi;gi.require_version('Adw','1')" 2>/dev/null || faltan+=("gir1.2-adw-1")
if [ ${#faltan[@]} -gt 0 ]; then
    echo "Faltan paquetes del sistema. Instalalos con:"
    echo "    sudo apt install ${faltan[*]}"
    exit 1
fi
echo "[1/5] Dependencias graficas: OK"

# ---------- 2. entorno de python con soporte HEIC ----------
if [ ! -x "$ORIGEN/.venv/bin/python" ]; then
    echo "[2/5] Creando entorno de Python..."
    python3 -m venv "$ORIGEN/.venv"
    "$ORIGEN/.venv/bin/pip" install --quiet --upgrade pip
    "$ORIGEN/.venv/bin/pip" install --quiet pillow pillow-heif
else
    echo "[2/5] Entorno de Python: ya existe"
fi
"$ORIGEN/.venv/bin/python" -c "import PIL, pillow_heif" 2>/dev/null \
    && echo "      soporte HEIC (iPhone): activo" \
    || echo "      AVISO: sin soporte HEIC; .venv/bin/pip install pillow-heif"

# ---------- 3. comandos ----------
mkdir -p "$BIN"
cat > "$BIN/optimizador-imagenes" <<LANZADOR
#!/usr/bin/env bash
exec python3 "$ORIGEN/gui.py" "\$@"
LANZADOR
cat > "$BIN/optimizar-imagenes" <<LANZADOR
#!/usr/bin/env bash
exec "$ORIGEN/.venv/bin/python" "$ORIGEN/optimizar.py" "\$@"
LANZADOR
chmod +x "$BIN/optimizador-imagenes" "$BIN/optimizar-imagenes"
echo "[3/5] Comandos instalados en $BIN"

# ---------- 4. icono y lanzador del escritorio ----------
for s in 32 48 64 128 256 512; do
    mkdir -p "$ICONOS/${s}x${s}/apps"
    cp "$ORIGEN/recursos/icono-$s.png" "$ICONOS/${s}x${s}/apps/$APPID.png"
done
gtk-update-icon-cache -f -t "$ICONOS" 2>/dev/null || true

mkdir -p "$APPS"
cat > "$APPS/$APPID.desktop" <<LANZADOR
[Desktop Entry]
Type=Application
Version=1.0
Name=Optimizador de Imagenes
GenericName=Compresor de imagenes
Comment=Reduce el peso de tus fotos sin perder calidad visible
Exec=$BIN/optimizador-imagenes %F
Icon=$APPID
Terminal=false
Categories=Graphics;Photography;2DGraphics;
Keywords=imagen;foto;comprimir;optimizar;reducir;peso;tamano;jpeg;heic;iphone;
MimeType=image/jpeg;image/png;image/webp;image/heic;image/heif;image/tiff;image/bmp;
StartupNotify=true
StartupWMClass=$APPID
LANZADOR
chmod +x "$APPS/$APPID.desktop"
update-desktop-database "$APPS" 2>/dev/null || true
echo "[4/5] Aplicacion registrada en el menu"

# ---------- 5. anclar al dock ----------
if command -v gsettings >/dev/null && gsettings writable org.gnome.shell favorite-apps >/dev/null 2>&1; then
    python3 - "$APPID.desktop" <<'PY'
import subprocess, sys, ast
d = sys.argv[1]
actuales = ast.literal_eval(
    subprocess.check_output(
        ["gsettings", "get", "org.gnome.shell", "favorite-apps"], text=True).strip())
if d in actuales:
    print("[5/5] Ya estaba en el dock")
else:
    actuales.append(d)
    subprocess.run(["gsettings", "set", "org.gnome.shell",
                    "favorite-apps", str(actuales)], check=True)
    print("[5/5] Anclada al dock")
PY
else
    echo "[5/5] No se detecto GNOME; anclala al dock a mano (clic derecho > Anadir a favoritos)"
fi

echo
echo "Listo. Abrila desde el dock, o con:  optimizador-imagenes"
echo "Desde la terminal (por lotes):       optimizar-imagenes ~/Pictures -p documento"
echo "Para desinstalar:                    $ORIGEN/desinstalar.sh"
