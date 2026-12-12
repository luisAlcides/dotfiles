# Windows 11 como apps nativas (WinApps + Docker)

Windows 11 corre en una máquina virtual dentro de Docker
([dockur/windows](https://github.com/dockur/windows), KVM) y
[WinApps](https://github.com/winapps-org/winapps) muestra cada programa
(Word, Excel, PowerPoint, Outlook…) **como una ventana más de Linux**, con su
icono en el menú de aplicaciones, usando FreeRDP 3 en modo RemoteApp.

| Ajuste | Valor |
|---|---|
| Windows | 11 25H2 en español, desde una ISO local |
| RAM / CPU / disco | 4 GB / 4 núcleos / 64 GB (lo justo para Office) |
| Disco de la VM | `~/VMs/windows` |
| Carpeta compartida | `~/Compartido` ↔ unidad `Z:` en Windows (y tu `/home` como `\\tsclient\home`) |
| Teclado | Español latinoamericano (`es-MX`, `0x080A`) |
| Pausa automática | Windows se **pausa** 30 s después de cerrar la última app y se **apaga** tras 5 min en pausa |

## Archivos

| Archivo | Destino |
|---|---|
| `compose.yaml` | `~/.config/winapps/compose.yaml`: la VM (plantilla, **pon tu contraseña**) |
| `winapps.conf` | `~/.config/winapps/winapps.conf`: conexión RDP de WinApps (plantilla, **misma contraseña**) |
| `bin/winapps-apagar-inactivo` + `systemd/` | Apaga la VM si lleva 5 min pausada (timer de usuario cada 2 min) |
| `bin/windows` | `windows`: abre el escritorio completo de Windows |

## Instalación paso a paso

### 1. Requisitos

```bash
# Virtualización activada en la BIOS (AMD-V / VT-x):
ls /dev/kvm

sudo apt install -y docker.io docker-compose-v2 freerdp3-x11 \
    git curl dialog netcat-openbsd iproute2 libnotify-bin
sudo usermod -aG docker,kvm "$USER"     # luego cierra sesión y vuelve a entrar
```

Descarga la ISO de Windows 11 en español desde la web de Microsoft y déjala en
`~/Downloads/Win11_25H2_Spanish_x64_v2.iso`. Si tiene otro nombre, cambia la
ruta en `compose.yaml`. Si quitas esa línea, dockur descarga Windows solo.

### 2. Configuración

```bash
mkdir -p ~/.config/winapps ~/VMs/windows ~/Compartido
cp compose.yaml winapps.conf ~/.config/winapps/
chmod 600 ~/.config/winapps/winapps.conf
# Elige una contraseña y ponla en los DOS archivos:
#   compose.yaml  → PASSWORD
#   winapps.conf  → RDP_PASS
# Si tu usuario no es "heracle", cámbialo también (USERNAME / RDP_USER).
nano ~/.config/winapps/compose.yaml ~/.config/winapps/winapps.conf
```

Los scripts `oem/` que preparan Windows para RemoteApp los pone WinApps.
Cópialos desde su repositorio (paso 4) **antes** de arrancar la VM:

```bash
git clone https://github.com/winapps-org/winapps.git ~/.local/bin/winapps-src
cp -r ~/.local/bin/winapps-src/oem ~/.config/winapps/
```

### 3. Instalar Windows

```bash
cd ~/.config/winapps && docker compose up -d
```

Sigue la instalación en el navegador: <http://127.0.0.1:8006>. Es automática
y tarda unos 20–40 min; termina cuando ves el escritorio de Windows. Ahí,
**instala Office** como en cualquier PC (inicia sesión con tu cuenta de Microsoft).

### 4. WinApps

```bash
ln -sf ~/.local/bin/winapps-src/bin/winapps ~/.local/bin/winapps
ln -sf ~/.local/bin/winapps-src/setup.sh   ~/.local/bin/winapps-setup
bash ~/.local/bin/winapps-src/setup.sh --user --setupAllOfficiallySupportedApps
```

Detecta los programas instalados en Windows y crea sus accesos en el menú de
aplicaciones (`~/.local/share/applications/`).

### 5. Pausa y apagado automáticos

```bash
install -Dm755 bin/winapps-apagar-inactivo ~/.local/bin/winapps-apagar-inactivo
install -Dm755 bin/windows                 ~/.local/bin/windows
cp systemd/winapps-apagar-inactivo.{service,timer} ~/.config/systemd/user/
systemctl --user daemon-reload
systemctl --user enable --now winapps-apagar-inactivo.timer
```

- WinApps **pausa** el contenedor 30 s después de cerrar la última app
  (`AUTOPAUSE="on"`, `AUTOPAUSE_TIME="30"`): deja de usar CPU, pero la RAM
  sigue ocupada.
- El timer lo **apaga** tras 5 min en pausa para liberar la RAM. Para cambiar
  el tiempo, ajusta `APAGAR_TRAS_MIN` en el script.
- Al abrir una app de Windows, WinApps arranca la VM solo (tarda ~1 min si estaba apagada).

## Uso

| Acción | Cómo |
|---|---|
| Abrir Word, Excel… | Desde el menú de aplicaciones, como cualquier programa |
| Escritorio completo de Windows | `windows` |
| Estado / arrancar / apagar | `docker ps` · `docker compose -f ~/.config/winapps/compose.yaml start` · `… stop` |
| Ver la VM por web | <http://127.0.0.1:8006> |

## Problemas que aparecieron y su solución

| Síntoma | Causa | Solución (ya aplicada en estos archivos) |
|---|---|---|
| `AVC444 not supported` | El FreeRDP de Ubuntu no trae H.264 | No usar `/gfx:AVC444` |
| Error de certificado o «Domain» con la contraseña | `/from-stdin` leía la contraseña como dominio | Usar `/args-from:stdin` (WinApps actual ya lo hace) |
| Pantalla negra | `/gfx` con este FreeRDP | Quitar `/gfx`; usar los `RDP_FLAGS` de `winapps.conf` |
| `winapps setup` falla por tiempo de espera | Windows sigue ocupado justo después de instalarse | `RDP_TIMEOUT="120"` y `BOOT_TIMEOUT="180"`; esperar a que termine y reintentar |
| Teclado en español de España | Distribución RDP por defecto | `/kbd:layout:0x0000080A` en `RDP_FLAGS` y `KEYBOARD: es-MX` |
| Lento | Poca RAM o CPU para la VM | 4 GB y 4 núcleos van bien para Office; no bajar de ahí |
