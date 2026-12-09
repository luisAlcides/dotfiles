#!/usr/bin/env bash
# Mejoras del sistema 2026-10-20 — pasos que necesitan sudo o tu sesión gráfica.
# Ejecútalo tú mismo en Kitty:  bash ~/work/dotfiles/scripts/mejoras-sistema.sh
# Documentación: ~/Documents/mejoras-sistema.md
set -e
step() { echo -e "\n\033[1;36m▶ $1\033[0m"; }
ME="$USER"

step "1 — Desactivar casper-md5check (resto del USB de instalación)"
sudo systemctl disable --now casper-md5check.service 2>/dev/null || true
sudo systemctl reset-failed casper-md5check.service 2>/dev/null || true

step "7, 8, 9, 10 — Paquetes: Docker, tmux, fd, restic, xclip"
sudo apt update
sudo apt install -y docker.io docker-compose-v2 tmux fd-find restic xclip
sudo usermod -aG docker "$ME"
sudo systemctl enable --now docker

step "2 — Timeshift: primer snapshot + programación diaria"
ROOT_DEV=$(findmnt -no SOURCE /)
sudo timeshift --create --snapshot-device "$ROOT_DEV" --comments "Antes de mejoras 2026-10-20" --tags O
sudo python3 - <<'PY'
import json
p = "/etc/timeshift/timeshift.json"
c = json.load(open(p))
c.update({"schedule_daily": "true", "count_daily": "5",
          "schedule_weekly": "true", "count_weekly": "3",
          "schedule_monthly": "false", "schedule_boot": "false", "schedule_hourly": "false"})
json.dump(c, open(p, "w"), indent=2)
PY
sudo timeshift --list | tail -4

step "5 — Open WebUI (ChatGPT local sobre Ollama) en http://localhost:3000"
sudo docker rm -f open-webui 2>/dev/null || true
sudo docker run -d --name open-webui --restart always --network host \
  -e PORT=3000 -e OLLAMA_BASE_URL=http://127.0.0.1:11434 \
  -v open-webui:/app/backend/data ghcr.io/open-webui/open-webui:main

step "10 — Respaldo restic de ~/work (clave + timer diario 13:00)"
mkdir -p ~/.config/restic
if [ ! -f ~/.config/restic/password ]; then
  (umask 077; head -c 32 /dev/urandom | base64 > ~/.config/restic/password)
  echo "⚠ Clave creada en ~/.config/restic/password — GUÁRDALA en tu gestor de contraseñas."
fi
chmod +x ~/.local/bin/{ask-ollama,prime-run,respaldo-work}
systemctl --user daemon-reload
systemctl --user enable --now respaldo-work.timer
echo "Primer respaldo (puede tardar unos minutos)…"
~/.local/bin/respaldo-work || echo "El respaldo falló: revisa con 'respaldo'"

step "6 — Atajo Super+Shift+A para preguntarle a Ollama"
BASE=/org/gnome/settings-daemon/plugins/media-keys/custom-keybindings
KEY="$BASE/ask-ollama/"
LIST=$(gsettings get org.gnome.settings-daemon.plugins.media-keys custom-keybindings)
if [[ "$LIST" != *ask-ollama* ]]; then
  gsettings set org.gnome.settings-daemon.plugins.media-keys custom-keybindings "${LIST%]*}, '$KEY']"
fi
S="org.gnome.settings-daemon.plugins.media-keys.custom-keybinding:$KEY"
gsettings set "$S" name "Preguntar a Ollama"
gsettings set "$S" command "$HOME/.local/bin/ask-ollama"
gsettings set "$S" binding "<Super><Shift>a"

echo -e "\n\033[1;32m✔ Listo. Cierra sesión y vuelve a entrar para usar docker sin sudo.\033[0m"
