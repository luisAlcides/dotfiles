#!/usr/bin/env bash
# Timeshift: UNA instantánea diaria del sistema (/), conservando solo la más
# reciente: al crear la nueva se borra la del día anterior.
#   - No usa el cron horario de Timeshift: lo lanza un timer de systemd una vez
#     al día (13:00, o al encender si la laptop estaba apagada), con prioridad
#     baja de CPU y disco. El resto del día no corre nada.
#   - Modo rsync (el disco es ext4), guardada en la misma partición de /.
#   - Solo lo necesario para volver a arrancar y usar el sistema: programas
#     (/usr, /opt, /snap), configuración (/etc), arranque (/boot) y el estado
#     de paquetes (/var/lib). Excluye /home (va a OneDrive), swap, cachés,
#     registros, temporales, Docker y los datos de PostgreSQL.
# Uso:  sudo bash timeshift/configurar-timeshift.sh
set -euo pipefail
[ "$(id -u)" -eq 0 ] || { echo "Ejecútalo con: sudo bash $0"; exit 1; }

# Partición donde se guardan las instantáneas: la misma de / (se detecta sola).
UUID_ROOT="$(findmnt -no UUID /)"
[ -n "$UUID_ROOT" ] || { echo "No pude detectar el UUID de /"; exit 1; }

echo "==> Instalando timeshift"
apt-get install -y timeshift

echo "==> Configuración (sin programación propia de Timeshift)"
mkdir -p /etc/timeshift
[ -f /etc/timeshift/timeshift.json ] && cp /etc/timeshift/timeshift.json /etc/timeshift/timeshift.json.antes
cat > /etc/timeshift/timeshift.json <<EOF
{
  "backup_device_uuid" : "$UUID_ROOT",
  "parent_device_uuid" : "",
  "do_first_run" : "false",
  "btrfs_mode" : "false",
  "include_btrfs_home_for_backup" : "false",
  "include_btrfs_home_for_restore" : "false",
  "stop_cron_emails" : "true",
  "schedule_monthly" : "false",
  "schedule_weekly" : "false",
  "schedule_daily" : "false",
  "schedule_hourly" : "false",
  "schedule_boot" : "false",
  "count_monthly" : "2",
  "count_weekly" : "3",
  "count_daily" : "1",
  "count_hourly" : "6",
  "count_boot" : "5",
  "date_format" : "%Y-%m-%d %H:%M:%S",
  "exclude" : [
    "/home/**",
    "/root/**",
    "/swap.img",
    "/var/cache/**",
    "/var/log/**",
    "/var/tmp/**",
    "/var/crash/**",
    "/var/lib/apt/lists/**",
    "/var/lib/snapd/cache/**",
    "/var/lib/docker/**",
    "/var/lib/containerd/**",
    "/var/lib/postgresql/**",
    "/usr/lib/debug/**"
  ],
  "exclude-apps" : []
}
EOF
# Por si el paquete dejó su cron horario: no lo queremos.
rm -f /etc/cron.d/timeshift-hourly /etc/cron.d/timeshift-boot

echo "==> Script diario: crea la nueva y borra las anteriores"
cat > /usr/local/sbin/timeshift-diario <<'EOF'
#!/usr/bin/env bash
# Crea una instantánea de Timeshift y, solo si salió bien, borra las anteriores.
set -euo pipefail
antes=$(timeshift --list --scripted 2>/dev/null | awk '/^[0-9]+ +>/ {print $3}')
timeshift --create --scripted --tags D --comments "Diaria"
for s in $antes; do
  echo "Borrando instantánea anterior: $s"
  timeshift --delete --snapshot "$s" --scripted
done
timeshift --list --scripted | sed -n '/^Num/,$p'
EOF
chmod 755 /usr/local/sbin/timeshift-diario

cat > /etc/systemd/system/timeshift-diario.service <<'EOF'
[Unit]
Description=Instantánea diaria de Timeshift (conserva solo la última)

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/timeshift-diario
Nice=19
CPUSchedulingPolicy=idle
IOSchedulingClass=idle
EOF

cat > /etc/systemd/system/timeshift-diario.timer <<'EOF'
[Unit]
Description=Instantánea diaria de Timeshift a las 13:00 (o al encender si se saltó)

[Timer]
OnCalendar=*-*-* 13:00
Persistent=true
RandomizedDelaySec=10min

[Install]
WantedBy=timers.target
EOF

systemctl daemon-reload
systemctl enable timeshift-diario.timer

echo "==> Primera instantánea (la primera vez tarda unos minutos)"
/usr/local/sbin/timeshift-diario
systemctl start timeshift-diario.timer

echo
systemctl list-timers timeshift-diario.timer --no-pager
echo
echo "Listo. Ver instantáneas: sudo timeshift --list   ·   Crear una ahora: sudo systemctl start timeshift-diario"
