# Escritorio Gruvbox

Toda la línea de diseño del escritorio (Ubuntu 26.04, GNOME 50, Wayland):

| Pieza | Qué es | De dónde sale |
|---|---|---|
| Tema GTK + barra superior | **Gruvbox-Light** | [Fausto-Korpsvart/Gruvbox-GTK-Theme](https://github.com/Fausto-Korpsvart/Gruvbox-GTK-Theme), commit fijo `578cd22`, instalado con `-c light` |
| Iconos | **Omarchy-Papercraft-Gruvbox-Light**: los iconos Papercraft de Omarchy 4.6 recoloreados en Gruvbox claro | `iconos/` (ya generados) |
| Cursor | **Gruvbox-Arcoiris**, arcoíris animado, 32 px | [`../cursor-gruvbox`](../cursor-gruvbox) |
| Terminal | **kitty** en Gruvbox oscuro, JetBrainsMono Nerd Font 15, abre maximizada | [`../kitty`](../kitty) |
| Prompt | starship | [`../starship`](../starship) |
| Fondo | `fondo/minimal2-dunas.png`: dunas oscuras minimalistas, generado con Python | `fondo/` |
| Color de acento | naranja | — |

## Instalar en otra PC

```bash
git clone https://github.com/luisAlcides/dotfiles.git ~/work/dotfiles
cd ~/work/dotfiles/escritorio-gruvbox
./install.sh                # pide sudo para los paquetes apt
```

Después **cierra sesión y vuelve a entrar** (en Wayland la barra superior y el
cursor solo se recargan así).

Qué hace `install.sh`, en orden:

1. `apt`: `sassc`, `kitty`, `python3-pil`, `gnome-shell-extension-user-theme`, motores GTK.
   Con `./install.sh --sin-sudo` se salta este paso.
2. Clona el tema GTK en `~/.local/share/theme-src/` (commit fijo) y lo instala en `~/.themes/Gruvbox-Light`.
3. Copia los iconos a `~/.local/share/icons/`.
4. Genera e instala el cursor (`../cursor-gruvbox/install.sh`).
5. Descarga JetBrainsMono Nerd Font si no está.
6. Copia la configuración de kitty a `~/.config/kitty/` (guarda la anterior como `kitty.conf.antes`).
7. Pone el fondo de pantalla.
8. Instala `tema-omarchy` / `tema-original` en `~/.local/bin` y crea los atajos.
9. Aplica el tema.

## Atajos

| Atajo | Acción |
|---|---|
| `Super+Alt+O` | Aplicar el tema Gruvbox (`tema-omarchy`) |
| `Super+Alt+R` | Volver al tema original de Ubuntu (Yaru), conservando el cursor (`tema-original`) |
| `Super+Enter` | Abrir kitty maximizada |

En la terminal, `kitty-theme` cambia el esquema de colores de kitty (temas en `kitty/themes/`).

## Notas

- `tema-omarchy` enlaza `~/.themes/Gruvbox-Light/gtk-4.0` en `~/.config/gtk-4.0`
  para que las apps libadwaita (GTK4) también tomen el tema; `tema-original` lo quita.
- La barra superior necesita la extensión **User Themes**; sin ella todo lo
  demás se aplica igual.
- Regenerar los iconos con otros colores (editar la paleta en `render-icons.py`):
  ```bash
  python3 -I iconos/render-icons.py iconos/plantillas/papercraft ~/.local/share/icons/Omarchy-Papercraft-Gruvbox-Light
  ```
  Hay otras plantillas de Omarchy: `plantillas/arcade` (pixel art) y `plantillas/original`.
- La carpeta [`../theme`](../theme) es el tema anterior de Linux Mint (WhiteSur); ya no se usa.
