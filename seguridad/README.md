# Seguridad: actualizar, blindar y analizar el sistema

`blindar.sh` deja un Ubuntu de escritorio (probado en 26.04) actualizado,
endurecido, analizado contra malware y con un laboratorio de ciberseguridad
(Docker + KVM). Es el procedimiento que se siguió el 2026-12-11 tras visitar
páginas sin HTTPS llenas de anuncios.

## Uso

```bash
sudo bash seguridad/blindar.sh                    # todo (≈1-1,5 h por el antivirus)
sudo bash seguridad/blindar.sh --sin-escaneo      # actualizar + blindar, sin análisis
sudo bash seguridad/blindar.sh --solo-escaneo     # repetir solo el análisis
sudo bash seguridad/blindar.sh --sin-laboratorio  # sin Docker ni KVM
```

Los informes quedan en `~/blindaje-logs/AAAA-MM-DD/`
(`clamav.txt`, `rkhunter.txt`, `chkrootkit.txt`, `lynis.txt`, `firmware.txt`).
Al terminar, **reiniciar**: kernel nuevo y grupos `docker`/`libvirt`/`kvm`.

## Escaneo mensual automático

ClamAV **no vigila en tiempo real**: las firmas se actualizan solas, el análisis no.
`configurar-escaneo.sh` instala un timer de systemd que lo hace solo:

```bash
sudo bash seguridad/configurar-escaneo.sh            # instalar (tras blindar.sh)
sudo bash seguridad/configurar-escaneo.sh --quitar   # desinstalar
sudo systemctl start --no-block escaneo-mensual      # lanzarlo ahora
journalctl -u escaneo-mensual -f                     # ver progreso
systemctl list-timers escaneo-mensual.timer          # próxima ejecución
```

- **Día 1 de cada mes a las 14:00.** Si el PC estaba apagado, se hace al encender
  (`Persistent=true`). Solo con el cargador conectado (`ConditionACPower`).
- **Prioridad mínima** de CPU y disco: el PC sigue usable mientras escanea (~1 h).
- **Notificación de escritorio** al empezar y al terminar: "todo limpio",
  "N avisos nuevos" o, en rojo, "malware detectado".
- **Sin ruido**: ignora EICAR y los falsos positivos de la tabla de abajo
  (solo si `dpkg --verify` confirma que los binarios son los oficiales; el
  "BPFDoor" solo se descarta si el PID es `chronyd`), y de rkhunter/chkrootkit
  avisa solo de lo **nuevo** respecto al mes anterior.
- Informes en `~/blindaje-logs/AAAA-MM-DD-mensual/` (`resumen.txt`,
  `amenazas.txt`, `*-nuevos.txt` y los informes completos).

Archivos: `/usr/local/sbin/escaneo-mensual`, `/etc/default/escaneo-mensual`
(usuario a notificar), `/etc/systemd/system/escaneo-mensual.{service,timer}`,
estado entre escaneos en `/var/lib/escaneo-mensual/`.

## Qué hace `blindar.sh`

| Paso | Detalle |
|---|---|
| Actualizar | `apt full-upgrade`, `autoremove`, `snap refresh`. El firmware (`fwupdmgr`) solo se lista, no se instala. |
| Herramientas | ClamAV, rkhunter, chkrootkit, Lynis, needrestart, debsums, apt-show-versions. |
| Firewall | UFW: denegar todo lo entrante, permitir lo saliente. |
| Actualizaciones automáticas | `unattended-upgrades` diario. |
| Kernel | `/etc/sysctl.d/99-blindaje.conf`: oculta punteros y dmesg, `ptrace` restringido, sin redirecciones ICMP ni source routing, anti-spoofing, SYN cookies. |
| Protocolos raros | `dccp`, `sctp`, `rds`, `tipc` deshabilitados (`/etc/modprobe.d/blindaje-protocolos.conf`). |
| Docker | `docker.io` + compose + buildx. `/etc/docker/daemon.json` con `"ip": "127.0.0.1"`. |
| KVM | `qemu`, `libvirt`, `virt-manager`, `ovmf`, red `default` en autoarranque. |
| Análisis | `freshclam` + ClamAV (home, temporales, `/etc`, `/opt`, `/usr/local`, `/boot`), rkhunter, chkrootkit, Lynis. |

Lo que **no** se aplica a propósito (estorba más de lo que protege en un PC personal):
bloquear USB, contraseña de GRUB, caducidad de contraseñas, fail2ban (no hay SSH).

## Trampas que aparecieron

- **Servidor de correo colado.** rkhunter *recomienda* `bsd-mailx`, que exige un
  MTA → apt instala **Postfix** escuchando en `0.0.0.0:25`. Si luego se quita
  Postfix, apt mete **Courier** (puertos 25, 465, 587) para satisfacer a
  `bsd-mailx`. Solución: instalar rkhunter con `--no-install-recommends` y, si ya
  pasó, `sudo apt purge bsd-mailx 'courier-*'` (o `postfix`). El script hace ambas cosas.
- **Docker se salta UFW.** Escribe sus propias reglas de iptables: un
  `docker run -p 8080:80` queda abierto a toda la red aunque UFW esté activo.
  Con `"ip": "127.0.0.1"` los puertos publicados van solo a localhost. Para
  exponer uno a propósito: `-p 0.0.0.0:8080:80`. Vital con laboratorios
  vulnerables (DVWA, Juice Shop).
- **Grupo `docker` = root.** Quien está en él puede montar `/` en un contenedor.
  Solo imágenes de fuentes confiables.

## Cómo leer los informes: falsos positivos conocidos

Verificar siempre antes de alarmarse: `dpkg -S <ruta>` (de qué paquete viene) y
`dpkg --verify <paquete>` (salida vacía = idéntico al oficial).

| Aviso | Qué es en realidad |
|---|---|
| ClamAV: `Eicar-Test-Signature FOUND` | Archivo de prueba estándar de antivirus (68 bytes de texto). Inofensivo. |
| chkrootkit: `basename`, `date`, `dirname`, `echo`, `env` → `INFECTED` | Ubuntu 25.10+ usa **uutils** (coreutils en Rust, `/usr/lib/cargo/bin/coreutils/`). chkrootkit no reconoce los binarios. Comprobar: `dpkg --verify rust-coreutils`. |
| chkrootkit: `Possible Linux BPFDoor Malware` en `/proc/<pid>/stack` | Mirar el PID con `ps -p <pid>`: era **chronyd** (sincroniza la hora). `dpkg --verify chrony`. |
| chkrootkit: `PACKET SNIFFER` (NetworkManager, wpa_supplicant) | Así funcionan la WiFi y DHCP. Normal. |
| chkrootkit: lista de archivos ocultos `[From Debian package: ...]` | Vienen de paquetes oficiales. Solo preocupa lo que **no** diga de qué paquete es. |
| rkhunter: `User/Group 'clamav' has been added` | Lo creó la instalación de ClamAV. |
| rkhunter: `lwp-request has been replaced by a script` | Es un script Perl legítimo en Debian/Ubuntu. |
| rkhunter: `Hidden file /etc/.updated`, `/etc/.resolv.conf.systemd-resolved.bak` | Archivos de systemd. Normales. |

**Lo que sí sería sospechoso:** procesos con binario en `/tmp`, `/dev/shm` o
`(deleted)`; conexiones a IPs desconocidas (`ss -tunp`); entradas raras en
`crontab -l`, `~/.config/autostart`, `~/.config/systemd/user`;
`~/.ssh/authorized_keys` con claves que no son tuyas; líneas con
`curl|wget|base64|/dev/tcp` en `~/.zshrc`; extensiones del navegador
desconocidas o sitios con permiso de notificaciones.

## Revisión rápida manual (sin sudo)

```bash
ss -tunp | grep -v 127.0.0                       # conexiones salientes
ss -tulnp                                        # qué escucha
ls ~/.config/autostart ~/.config/systemd/user    # arranque automático
crontab -l; cat ~/.ssh/authorized_keys           # persistencia
find /tmp /dev/shm /var/tmp -type f -perm -u+x   # ejecutables en temporales
```
