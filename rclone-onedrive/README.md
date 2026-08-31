# OneDrive en Linux con rclone

Monta OneDrive (cuenta de empresa) como una carpeta normal en Linux y añade un
indicador de nube en la barra superior de GNOME que muestra qué se está
subiendo, qué falló y permite pausar la sincronización.

Nació de un problema concreto: las carpetas de OneDrive enlazadas desde
Windows con *junctions* de NTFS no funcionan en Linux, y los archivos con
*Archivos bajo demanda* ni siquiera están en el disco.

## Qué incluye

| Ruta | Qué es |
|---|---|
| `src/indicator.py` | Indicador GTK de la barra: icono, menú y estados |
| `src/odcommon.py` | Cliente de la API local de rclone y lógica de pausa |
| `src/odsync.py` | Resumen en texto de lo que se está subiendo |
| `src/odpause.py` | `pause` / `resume` / `toggle` / `status` |
| `icons/` | Los cinco iconos de nube, como tema `hicolor` |
| `systemd/` | Servicios de usuario: el montaje y el indicador |
| `aliases.zsh` | Aliases para zsh |
| `examples/` | Plantillas de los archivos con credenciales |

## Requisitos

```bash
sudo apt install rclone python3-gi gir1.2-ayatanaappindicator3-0.1
```

En GNOME hace falta la extensión **AppIndicator and KStatusNotifierItem
Support** para que se vea el icono de la barra.

## Instalación

1. Crea el remote de rclone:

   ```bash
   rclone config
   ```

   Llámalo `onedrive`. **Cuidado al elegir el drive**: en cuentas de empresa
   rclone ofrece varias bibliotecas y es fácil escoger una equivocada (por
   ejemplo `PersonalCacheLibrary`, cuya raíz sólo contiene `WebPartCache`).
   Comprueba que es el correcto con `rclone lsd onedrive:`: debe listar tus
   carpetas. Ver `examples/rclone.conf.example`.

2. Ejecuta el instalador:

   ```bash
   ./install.sh
   ```

   Genera las credenciales de la API local, instala y arranca los dos
   servicios, y añade los aliases a `~/.zshrc`.

## Uso

| Alias | Qué hace |
|---|---|
| `od` | Ir a `~/OneDrive` |
| `odls` | Listar la raíz |
| `odopen` | Abrir en el explorador de archivos |
| `odsync` | Qué se está subiendo ahora mismo |
| `odpause` / `odresume` / `odtoggle` | Pausar y reanudar |
| `odup` / `oddown` / `odrs` / `odst` | Montar, desmontar, reiniciar, estado |
| `odlog` / `oderr` | Log en vivo y últimos errores |
| `odind` / `odindst` | Reiniciar el indicador y ver su estado |
| `odrc` | Llamada cruda a la API, p. ej. `odrc vfs/stats` |

El icono de la barra cambia según el estado:

| Icono | Significado |
|---|---|
| Nube | Todo sincronizado |
| Nube con flecha ↑ y número | Subiendo |
| Nube con ⚠ y número | Archivos que no se subieron |
| Nube con ❚❚ | Sincronización en pausa |
| Nube tachada | Desmontado |

Su menú lista los archivos en vuelo con su porcentaje y velocidad, los que
fallaron, y ofrece pausar, reanudar, abrir la carpeta, ver el log y reiniciar
el montaje.

## Sobre la pausa

Pausar **desmonta** `~/OneDrive`. Los archivos que aún no se habían subido
quedan intactos en la caché VFS (`~/.cache/rclone/vfs`) con sus metadatos, y
rclone retoma la subida solo al reanudar.

La contrapartida es que **mientras está en pausa la carpeta no es accesible**.

Es deliberado: las dos alternativas que sí mantendrían la carpeta montada
fallan en rclone 1.60, y conviene saberlo antes de intentarlas.

- **Limitar el ancho de banda a casi cero** (`core/bwlimit rate=1B`). El
  límite se aplica también al servidor de la propia API de control, así que
  con él puesto rclone deja de responder y **ya no se puede reanudar**.
  Con `1K` la API responde, pero eso no es una pausa real.
- **Poner `Transfers = 0`** (`options/set`). No sólo detiene las subidas:
  **bloquea las escrituras** en el punto de montaje y cuelga la carpeta.

También se probó alargar `vfs.WriteBack`: no impide las subidas, sólo cambia
cuándo se encolan.

Como al pausar puede haber una subida en curso y rclone espera a terminarla,
el servicio lleva `TimeoutStopSec=15` y `SuccessExitStatus`; así la pausa
tarda ~2 s y no deja el servicio en estado `failed`. El archivo interrumpido
no se corrompe: está completo en la caché y se reintenta entero al reanudar.

## Archivos sensibles

Estos dos **nunca** deben entrar al repositorio, y el `.gitignore` los bloquea:

| Archivo real | Plantilla en el repo |
|---|---|
| `~/.config/rclone/rclone.conf` | `examples/rclone.conf.example` |
| `~/.config/rclone/rc.env` | `examples/rc.env.example` |

El primero contiene el token OAuth de la cuenta; el segundo, la contraseña de
la API local de rclone. `install.sh` genera el `rc.env` con una contraseña
aleatoria y permisos `600`.

## Notas

- El montaje usa caché VFS completa (hasta 10 GB, 7 días), así que los
  archivos se editan como locales y se suben en segundo plano. Al guardar algo
  grande, no apagues enseguida: `odsync` dice cuántos quedan por subir.
- La API local escucha en `127.0.0.1:5572` protegida con usuario y contraseña.
- Los cambios hechos desde otro equipo tardan hasta un minuto en verse
  (`--poll-interval 1m`).
