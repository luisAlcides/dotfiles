# cursor-gruvbox

Tema de cursores **Gruvbox-Arcoiris**: cada puntero va relleno con un
degradado por todos los colores vivos de Gruvbox (rojo `#fb4934`, naranja
`#fe8019`, amarillo `#fabd2f`, verde `#b8bb26`, aqua `#8ec07c`, azul `#83a598`,
púrpura `#d3869b`), con borde `#282828`. Los colores **fluyen**: cada cursor
es una animación de 20 cuadros (80 ms) en la que el arcoíris avanza en bucle,
una vuelta cada 1,6 s. «Ocupado» y «Cargando» añaden un aro que gira. El de
«prohibido» se queda en rojo fijo para reconocerlo al instante.

Velocidad y suavidad se cambian con `FRAMES` y `DELAY` al principio de
`generar.py`.

```sh
./install.sh        # genera, instala en ~/.local/share/icons y lo activa a 32 px
./install.sh 40     # igual, pero más grande
```

Los cursores no se versionan: `generar.py` los dibuja con Pillow y escribe el
formato Xcursor él mismo (no hace falta `xcursorgen`). Para cambiar formas o
colores, edita `generar.py` y vuelve a ejecutar `install.sh`.

Los nombres que no dibuja (lupa, etc.) los hereda de `Yaru`.

Para volver al cursor de Ubuntu:

```sh
gsettings reset org.gnome.desktop.interface cursor-theme
gsettings reset org.gnome.desktop.interface cursor-size
```
