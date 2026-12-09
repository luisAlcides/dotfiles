#!/usr/bin/env bash
# Hace que Ollama no ponga lenta la computadora: baja su prioridad de CPU y le ahorra memoria de GPU.
# Uso:  sudo bash ~/work/dotfiles/scripts/ollama-ligero.sh
set -e
mkdir -p /etc/systemd/system/ollama.service.d
cat > /etc/systemd/system/ollama.service.d/ligero.conf <<'EOF'
[Service]
# Prioridad baja: el escritorio, el navegador y la terminal van primero
Nice=10
CPUWeight=20
IOSchedulingClass=idle
# Un solo modelo y una sola respuesta a la vez
Environment="OLLAMA_MAX_LOADED_MODELS=1"
Environment="OLLAMA_NUM_PARALLEL=1"
# Memoria de contexto más compacta: cabe más del modelo en la GPU
Environment="OLLAMA_FLASH_ATTENTION=1"
Environment="OLLAMA_KV_CACHE_TYPE=q8_0"
# Libera la RAM y la GPU a los 2 minutos sin uso
Environment="OLLAMA_KEEP_ALIVE=2m"
EOF
systemctl daemon-reload
systemctl restart ollama
echo "Listo: Ollama ahora corre con prioridad baja."
