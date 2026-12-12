# theme/

Recursos que `../install-theme.sh` despliega para replicar el aspecto del
escritorio. Lo que no cabe aqui (WhiteSur GTK, iconos, cursores) lo baja el
script del upstream de vinceliuice.

| Ruta | Destino | Por que esta versionado |
|---|---|---|
| `background.jpg` | `~/.config/background` | El fondo concreto que usa el escritorio. |
| `gtk-3.0/settings.ini` | `~/.config/gtk-3.0/settings.ini` | GTK3 en claro (`prefer-dark-theme=0`). |
| `gtk-4.0/settings.ini` | `~/.config/gtk-4.0/settings.ini` | GTK4 en oscuro (`prefer-dark-theme=1`). |
| `extensions/appmenu-is-back@fthx` | `~/.local/share/gnome-shell/extensions/` | No esta empaquetada en Ubuntu. Reescrita para GNOME 50: el autor la abandono y GNOME quito el boton que reactivaba. |
| `extensions/appindicatorsupport@rgcjonas.gmail.com` | `~/.local/share/gnome-shell/extensions/` | El paquete de Ubuntu usa otro UUID (`ubuntu-appindicators@ubuntu.com`). |

`gsconnect` se instala desde apt: mismo UUID y trae sus units de systemd.
