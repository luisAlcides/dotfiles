#!/usr/bin/env bash
# ==============================================================================
#  blindar.sh — Actualiza, blinda y analiza un Ubuntu de escritorio
# ==============================================================================
#   sudo bash seguridad/blindar.sh                   todo (≈1-1,5 h por el antivirus)
#   sudo bash seguridad/blindar.sh --sin-escaneo     actualizar + blindar, sin análisis
#   sudo bash seguridad/blindar.sh --solo-escaneo    solo el análisis (antivirus, rootkits, Lynis)
#   sudo bash seguridad/blindar.sh --sin-laboratorio sin Docker ni KVM
#
#  Los informes quedan en ~/blindaje-logs/AAAA-MM-DD/ (del usuario que usó sudo).
#  Cómo leerlos y qué avisos son falsos positivos: seguridad/README.md
# ==============================================================================
set -u
[[ "${1:-}" == -h || "${1:-}" == --help ]] && { sed -n '2,12p' "$0"; exit 0; }
[ "$(id -u)" -eq 0 ] || { echo "Ejecuta con sudo: sudo bash $0"; exit 1; }
USR="${SUDO_USER:-}"
[ -n "$USR" ] && [ "$USR" != root ] || { echo "Ejecútalo con sudo desde tu usuario, no como root directo."; exit 1; }
HOME_USR=$(getent passwd "$USR" | cut -d: -f6)

ESCANEO=1; BLINDAR=1; LAB=1
for a in "$@"; do case "$a" in
    --sin-escaneo) ESCANEO=0 ;;
    --solo-escaneo) BLINDAR=0; LAB=0 ;;
    --sin-laboratorio) LAB=0 ;;
    -h|--help) sed -n '2,12p' "$0"; exit 0 ;;
    *) echo "Opción desconocida: $a"; exit 1 ;;
esac; done

LOG="$HOME_USR/blindaje-logs/$(date +%F)"
mkdir -p "$LOG"
export DEBIAN_FRONTEND=noninteractive
APT="apt-get -y -o Dpkg::Options::=--force-confold"
paso(){ printf '\n\033[1;33m==> %s\033[0m\n' "$*"; }
ok(){ printf '\033[1;32m[OK]\033[0m %s\n' "$*"; }

if (( BLINDAR )); then
# 1. Actualizar todo -------------------------------------------------------------
paso "Actualizando paquetes (apt), snaps y revisando firmware"
apt-get update 2>&1 | tail -1
$APT full-upgrade 2>&1 | tail -2
$APT autoremove --purge 2>&1 | tail -1
snap refresh 2>&1 | tail -3
fwupdmgr refresh --force >/dev/null 2>&1
fwupdmgr get-updates > "$LOG/firmware.txt" 2>&1
echo "Firmware disponible (no se instala solo): $LOG/firmware.txt"

# 2. Herramientas de seguridad ---------------------------------------------------
paso "Instalando ClamAV, rkhunter, chkrootkit, Lynis y utilidades"
# --no-install-recommends: rkhunter recomienda un servidor de correo (Postfix)
# que se queda escuchando en el puerto 25. En un escritorio no hace falta.
$APT install --no-install-recommends rkhunter chkrootkit 2>&1 | tail -1
$APT install clamav clamav-daemon lynis needrestart debsums apt-show-versions 2>&1 | tail -1
# Si ya se coló (bsd-mailx exige un MTA: al quitar Postfix, apt mete Courier),
# quitar el cliente de correo y cualquier servidor SMTP expuesto en el puerto 25.
if ss -tln | grep -qE '(0\.0\.0\.0|\*|\[::\]):25 '; then
    MTA=$(dpkg-query -W -f='${Package} ${Status}\n' bsd-mailx postfix exim4 'exim4-*' 'courier-*' 2>/dev/null \
          | awk '/ installed$/{print $1}')
    [ -n "$MTA" ] && $APT purge $MTA 2>&1 | tail -1 && ok "Quitado servidor de correo expuesto: $(echo $MTA)"
fi

# 3. Blindaje --------------------------------------------------------------------
paso "Firewall (UFW): bloquear lo entrante, permitir lo saliente"
ufw default deny incoming >/dev/null
ufw default allow outgoing >/dev/null
ufw --force enable >/dev/null
ok "$(ufw status | head -1)"

paso "Actualizaciones de seguridad automáticas"
printf 'APT::Periodic::Update-Package-Lists "1";\nAPT::Periodic::Unattended-Upgrade "1";\nAPT::Periodic::AutocleanInterval "7";\n' \
    > /etc/apt/apt.conf.d/20auto-upgrades
systemctl enable --now unattended-upgrades >/dev/null 2>&1 && ok "unattended-upgrades activo"

paso "Endurecimiento del kernel (sysctl)"
cat > /etc/sysctl.d/99-blindaje.conf <<'EOF'
# Ocultar direcciones del kernel y dmesg a usuarios normales
kernel.kptr_restrict = 2
kernel.dmesg_restrict = 1
# Un proceso solo puede inspeccionar (ptrace) a sus hijos
kernel.yama.ptrace_scope = 1
# Ignorar redirecciones ICMP y enrutamiento de origen (ataques MITM en la red)
net.ipv4.conf.all.accept_redirects = 0
net.ipv4.conf.default.accept_redirects = 0
net.ipv6.conf.all.accept_redirects = 0
net.ipv6.conf.default.accept_redirects = 0
net.ipv4.conf.all.send_redirects = 0
net.ipv4.conf.all.accept_source_route = 0
net.ipv6.conf.all.accept_source_route = 0
# Anti-spoofing, registro de paquetes imposibles, protección SYN flood
net.ipv4.conf.all.rp_filter = 1
net.ipv4.conf.all.log_martians = 1
net.ipv4.tcp_syncookies = 1
net.ipv4.icmp_echo_ignore_broadcasts = 1
# Enlaces y volcados de memoria
fs.protected_symlinks = 1
fs.protected_hardlinks = 1
fs.suid_dumpable = 0
EOF
sysctl --system >/dev/null 2>&1 && ok "sysctl aplicado (/etc/sysctl.d/99-blindaje.conf)"

paso "Deshabilitar protocolos de red que no usa un escritorio (dccp, sctp, rds, tipc)"
printf 'install dccp /bin/false\ninstall sctp /bin/false\ninstall rds /bin/false\ninstall tipc /bin/false\n' \
    > /etc/modprobe.d/blindaje-protocolos.conf
ok "/etc/modprobe.d/blindaje-protocolos.conf"

paso "Limpiar restos de paquetes desinstalados"
RC=$(dpkg -l | awk '/^rc/{print $2}')
[ -n "$RC" ] && dpkg --purge $RC >/dev/null 2>&1 && ok "Purgados $(echo $RC | wc -w) paquetes" || ok "Nada que purgar"
fi

# 4. Laboratorio: Docker + KVM ----------------------------------------------------
if (( LAB )); then
paso "Docker (puertos publicados solo en localhost por defecto)"
$APT install docker.io docker-compose-v2 docker-buildx 2>&1 | tail -1
mkdir -p /etc/docker
# Docker escribe sus propias reglas de iptables y se salta UFW: con "ip"
# un `-p 8080:80` queda en 127.0.0.1:8080 y no expuesto a la WiFi.
[ -f /etc/docker/daemon.json ] || cat > /etc/docker/daemon.json <<'EOF'
{
  "ip": "127.0.0.1",
  "log-driver": "json-file",
  "log-opts": { "max-size": "10m", "max-file": "3" }
}
EOF
systemctl enable --now docker >/dev/null 2>&1
usermod -aG docker "$USR"
docker run --rm hello-world 2>&1 | grep -q "Hello from Docker" && ok "Docker funciona" || echo "AVISO: docker no respondió"

paso "Máquinas virtuales (KVM + virt-manager)"
if grep -qE 'vmx|svm' /proc/cpuinfo; then
    $APT install qemu-system-x86 qemu-utils libvirt-daemon-system libvirt-clients virt-manager ovmf 2>&1 | tail -1
    usermod -aG libvirt,kvm "$USR"
    systemctl enable --now libvirtd >/dev/null 2>&1
    virsh -c qemu:///system net-autostart default >/dev/null 2>&1
    virsh -c qemu:///system net-start default >/dev/null 2>&1
    ok "KVM listo (abre 'Gestor de máquinas virtuales')"
else
    echo "AVISO: la CPU no tiene virtualización activada (VT-x/AMD-V en la BIOS). Se salta KVM."
fi
fi

# 5. Análisis -----------------------------------------------------------------------
if (( ESCANEO )); then
for t in clamscan rkhunter chkrootkit lynis; do
    command -v $t >/dev/null || { echo "Falta $t: ejecuta antes sin --solo-escaneo"; exit 1; }
done

paso "Firmas del antivirus"
systemctl stop clamav-freshclam >/dev/null 2>&1
freshclam 2>&1 | tail -2
systemctl enable --now clamav-freshclam >/dev/null 2>&1

paso "Rootkits: rkhunter + chkrootkit"
sed -i 's|^WEB_CMD=.*|WEB_CMD=""|' /etc/rkhunter.conf 2>/dev/null
rkhunter --update >/dev/null 2>&1
rkhunter --propupd -q
rkhunter --check --sk --rwo > "$LOG/rkhunter.txt" 2>&1
chkrootkit -q > "$LOG/chkrootkit.txt" 2>&1
echo "rkhunter: $(grep -c Warning "$LOG/rkhunter.txt") avisos · chkrootkit: $(grep -c INFECTED "$LOG/chkrootkit.txt") 'INFECTED'"

paso "Antivirus ClamAV (home, temporales y sistema) — tarda bastante"
clamscan -r -i --max-filesize=200M --max-scansize=400M \
    --exclude-dir='/\.local/ollama' --exclude-dir='/\.ollama/models' \
    --exclude-dir='/\.cache' --exclude-dir='/node_modules' \
    /home /tmp /var/tmp /dev/shm /opt /usr/local /etc /root /boot \
    > "$LOG/clamav.txt" 2>&1
grep -E "Scanned files|Infected files|Time:" "$LOG/clamav.txt"
grep FOUND "$LOG/clamav.txt" || ok "Sin archivos infectados"

paso "Auditoría Lynis"
lynis audit system --quick --no-colors > "$LOG/lynis.txt" 2>&1
grep -E "Hardening index" "$LOG/lynis.txt"
fi

chown -R "$USR:$USR" "$HOME_USR/blindaje-logs"
echo
ok "Terminado. Informes en $LOG"
[ -f /var/run/reboot-required ] && echo "Hay que REINICIAR (kernel nuevo)."
(( LAB )) && echo "Cierra sesión o reinicia para que valgan los grupos docker/libvirt/kvm."
