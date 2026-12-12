#!/usr/bin/env bash
# Instala el escaneo antimalware mensual automático (timer de systemd).
#   sudo bash seguridad/configurar-escaneo.sh            instalar / actualizar
#   sudo bash seguridad/configurar-escaneo.sh --quitar   desinstalar
set -euo pipefail
[ "$(id -u)" -eq 0 ] || { echo "Ejecuta con sudo: sudo bash $0"; exit 1; }
AQUI="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
USR="${SUDO_USER:-}"
[ -n "$USR" ] && [ "$USR" != root ] || { echo "Ejecútalo con sudo desde tu usuario."; exit 1; }
ok(){ printf '\033[1;32m[OK]\033[0m %s\n' "$*"; }

if [[ "${1:-}" == --quitar ]]; then
    systemctl disable --now escaneo-mensual.timer 2>/dev/null || true
    rm -f /etc/systemd/system/escaneo-mensual.{service,timer} /usr/local/sbin/escaneo-mensual /etc/default/escaneo-mensual
    rm -rf /var/lib/escaneo-mensual
    systemctl daemon-reload; ok "Escaneo mensual desinstalado (los informes en ~/blindaje-logs se conservan)"
    exit 0
fi

for t in clamscan rkhunter chkrootkit notify-send; do
    command -v $t >/dev/null || { echo "Falta $t. Ejecuta antes: sudo bash $AQUI/blindar.sh --sin-escaneo"; exit 1; }
done

install -Dm755 "$AQUI/escaneo-mensual" /usr/local/sbin/escaneo-mensual
echo "USUARIO=$USR" > /etc/default/escaneo-mensual

cat > /etc/systemd/system/escaneo-mensual.service <<'EOF'
[Unit]
Description=Escaneo antimalware mensual (ClamAV + rkhunter + chkrootkit)
After=network-online.target
# En portátil: no gastar batería en un análisis de una hora
ConditionACPower=true

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/escaneo-mensual
# Prioridad mínima: el PC sigue usable mientras escanea
Nice=19
IOSchedulingClass=idle
CPUSchedulingPolicy=idle
TimeoutStartSec=4h
EOF

cat > /etc/systemd/system/escaneo-mensual.timer <<'EOF'
[Unit]
Description=Lanza el escaneo antimalware el día 1 de cada mes

[Timer]
# Día 1 a las 14:00; si el PC estaba apagado, se hace al encender (+10 min)
OnCalendar=*-*-01 14:00:00
Persistent=true
RandomizedDelaySec=10min

[Install]
WantedBy=timers.target
EOF

systemctl daemon-reload
systemctl enable --now escaneo-mensual.timer >/dev/null
ok "Timer activo. Próxima ejecución:"
systemctl list-timers escaneo-mensual.timer --no-pager | sed -n '2p'
echo
echo "Lanzarlo ahora:  sudo systemctl start --no-block escaneo-mensual"
echo "Ver progreso:    journalctl -u escaneo-mensual -f"
echo "Informes:        ~/blindaje-logs/AAAA-MM-DD-mensual/resumen.txt"
