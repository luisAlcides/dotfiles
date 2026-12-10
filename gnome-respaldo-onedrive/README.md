# Respaldo a OneDrive + indicador de GNOME

Copia diaria de `Documents`, `Downloads`, `Pictures`, `Videos` y `Music` a
`onedrive:Respaldo-Linux/` con rclone, y una extensión de GNOME que muestra
en la barra superior qué se está subiendo.

| Ruta | Qué es |
|---|---|
| `bin/respaldo-onedrive` | El respaldo (`rclone sync` por carpeta) |
| `systemd/` | Servicio + timer de usuario: todos los días a las 16:00 (o al encender si se saltó) |
| `extension/` | Indicador: carpeta, %, velocidad, tiempo restante, archivos en curso, pausa |

## Cómo funciona

- **Solo sube lo nuevo o modificado.** Lo que muevas o renombres en la laptop
  se mueve también en OneDrive sin volver a subirlo (`--track-renames`).
- **Lo borrado en la laptop no se pierde**: pasa a
  `Respaldo-Linux/_eliminados/<fecha>/` y se queda ahí para siempre.
- **Versiones**: la versión anterior de un archivo modificado va a
  `Respaldo-Linux/_versiones/<fecha>/` y se guarda 90 días.
- **Excluye** ISOs, entornos (`node_modules`, `.venv`…), llaves privadas,
  archivos `.env` y lo que pongas en `~/.config/respaldo-onedrive/excluir.txt`
  (una regla de rclone por línea; ese archivo no se versiona).
- **Progreso**: el script escribe `~/.cache/respaldo-onedrive/estado.json` y
  `stats.json` cada 2 s; la extensión los lee.
- **Pausa**: `systemctl --user stop respaldo-onedrive` (o cerrar sesión) deja
  el estado en «pausado»; «Respaldar ahora» continúa sin volver a subir lo hecho.
- **Avisos**: notificación al empezar, al terminar y si algo falla.

## Instalación

```bash
rclone config          # remote llamado "onedrive"
./install.sh
```

Registro: `~/.cache/respaldo-onedrive/respaldo.log`
