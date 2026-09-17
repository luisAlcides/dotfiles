#!/usr/bin/env bash
# Quita la aplicacion del dock, del menu y los comandos. No borra esta carpeta
# ni ninguna imagen tuya.
set -euo pipefail
APPID="io.github.heracle.OptimizadorImagenes"

python3 - "$APPID.desktop" <<'PY' || true
import subprocess, sys, ast
d = sys.argv[1]
actuales = ast.literal_eval(subprocess.check_output(
    ["gsettings", "get", "org.gnome.shell", "favorite-apps"], text=True).strip())
if d in actuales:
    actuales.remove(d)
    subprocess.run(["gsettings", "set", "org.gnome.shell",
                    "favorite-apps", str(actuales)], check=True)
    print("Quitada del dock")
PY

rm -f "$HOME/.local/share/applications/$APPID.desktop"
rm -f "$HOME/.local/bin/optimizador-imagenes" "$HOME/.local/bin/optimizar-imagenes"
for s in 32 48 64 128 256 512; do
    rm -f "$HOME/.local/share/icons/hicolor/${s}x${s}/apps/$APPID.png"
done
update-desktop-database "$HOME/.local/share/applications" 2>/dev/null || true
gtk-update-icon-cache -f -t "$HOME/.local/share/icons/hicolor" 2>/dev/null || true
echo "Desinstalada. La carpeta del programa sigue intacta."
