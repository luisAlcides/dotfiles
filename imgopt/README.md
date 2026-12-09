# optimizar — reductor de peso de imagenes en lote

Comprime fotos (iPhone, camara, escaneos) sin perder calidad visual apreciable.
Procesa muchas imagenes a la vez, en paralelo, y **nunca toca los originales**:
siempre escribe en una carpeta de salida.

Probado con 78 fotos del iPhone 17 Pro Max: **636 MB -> 44 MB en 6 segundos.**

## Instalacion

```bash
cd ~/work/imgopt
./instalar.sh          # sin sudo; deja la app en el dock y en el menu
```

Instala el entorno con soporte HEIC, el icono, el lanzador del escritorio y
dos comandos: `optimizador-imagenes` (ventana) y `optimizar-imagenes` (terminal).
Para quitarla: `./desinstalar.sh` (no borra esta carpeta ni ninguna imagen).

## Interfaz grafica

Abrila desde el dock. Podes arrastrar fotos o carpetas a la ventana (varias
a la vez), o usar "Abrir con..." desde el explorador de archivos. El boton
"Agregar carpetas" deja marcar varias con Ctrl o Shift + clic.

- **Guarda todo como se lo pasaste**: cada carpeta conserva su nombre y sus
  subcarpetas dentro del destino (ver "Como queda guardado").

- Muestra cuantas imagenes hay y cuanto pesan antes de empezar.
- Barra de progreso archivo por archivo, con boton de cancelar.
- Al terminar informa cuanto ahorraste y abre la carpeta del resultado.
- **Avisa si vas a guardar en la misma carpeta de los originales**, porque
  quedarian mezclados y despues es facil borrar el archivo equivocado.

## Uso desde la terminal

```bash
optimizar-imagenes ~/Pictures/2026/09/05                   # -> ./optimizadas
optimizar-imagenes ~/Pictures/2026/09/05 -o ~/comprimidas  # elegir destino
optimizar-imagenes foto1.JPG foto2.HEIC -o salida/         # archivos sueltos
optimizar-imagenes viaje/ boda/ -o salida/                 # varias carpetas
```

## Como queda guardado

El destino reproduce lo que le pasaste, subcarpetas incluidas:

```
viaje/dia1/a.jpg                 salida/viaje/dia1/a.jpg
viaje/dia1/playa/b.png    ->     salida/viaje/dia1/playa/b.jpg
boda/fiesta/e.jpg                salida/boda/fiesta/e.jpg
suelta.heic                      salida/suelta.jpg
```

- Con **varias carpetas**, cada una queda con su nombre dentro del destino.
- Con **una sola carpeta**, su contenido va directo al destino (no se repite
  el nombre): `viaje/dia1/a.jpg -> viaje/optimizadas/dia1/a.jpg`.
- Los **archivos sueltos** van a la raiz del destino.
- Si dos carpetas se llaman igual, o dos imagenes terminarian con el mismo
  nombre, la segunda recibe un `-2` (`boda-2/`, `foto-2.jpg`); nada se pisa.
- En la ventana, el destino por defecto es `optimizadas` dentro de la carpeta
  que contiene todo lo elegido (o dentro de la carpeta, si es una sola).

## Presets

| Preset       | Lado mayor | Formato | Para que sirve                          | ~Peso final |
|--------------|-----------|---------|------------------------------------------|-------------|
| `max`        | 1600 px   | WebP    | WhatsApp, correo, maxima reduccion       | ~250 KB     |
| `web`        | 2048 px   | JPEG    | Uso general (por defecto)                | ~550 KB     |
| `documento`  | 2200 px   | JPEG    | Papeles, formularios, texto escrito      | ~800 KB     |
| `alta`       | 3000 px   | JPEG    | Conservar detalle para imprimir          | ~1.5 MB     |
| `original`   | sin tocar | JPEG    | Solo recomprimir, sin redimensionar      | variable    |

```bash
optimizar-imagenes fotos/ --preset max
optimizar-imagenes fotos/ --preset documento     # recomendado para tus checklists
```

## Peso maximo garantizado

Ajusta la calidad automaticamente (y si hace falta, las dimensiones) para que
ninguna imagen supere el limite:

```bash
optimizar-imagenes fotos/ --max-kb 300      # ninguna pasa de 300 KB
optimizar-imagenes fotos/ --max-kb 100      # limite duro de 100 KB
```

## Opciones utiles

| Opcion | Que hace |
|--------|----------|
| `-o, --salida CARPETA` | Carpeta de destino (por defecto `optimizadas`) |
| `-p, --preset NOMBRE`  | Ver tabla de arriba |
| `--max-kb N`           | Peso maximo por imagen en KB |
| `--lado-max N`         | Lado mayor en px (`0` = no redimensionar) |
| `-q, --calidad N`      | Calidad 1-100 (mas alto = mejor y mas pesado) |
| `-f, --formato`        | `jpeg`, `webp`, `png` o `auto` |
| `--nitidez`            | Realza bordes tras reducir (mejora el texto) |
| `--conservar-exif`     | Mantiene fecha, GPS y datos de camara |
| `--plano`              | Todo en una carpeta, sin recrear subcarpetas |
| `--sobrescribir`       | Reemplaza archivos ya existentes en el destino |
| `-j N`                 | Procesos en paralelo (por defecto: nucleos del CPU) |

## Que hace por dentro

1. Aplica la rotacion EXIF y la elimina — el iPhone guarda las fotos giradas
   con una etiqueta de orientacion que muchos programas ignoran.
2. Redimensiona por el lado mayor con Lanczos (el remuestreo mas nitido).
3. Recomprime con JPEG progresivo optimizado o WebP.
4. Quita metadatos por defecto (ubicacion GPS incluida). Usa `--conservar-exif`
   si los necesitas.
5. Si al comprimir el archivo quedara mas pesado que el original, copia el
   original tal cual.
6. Ignora lo que ya esta en la carpeta de destino, para no recomprimir sus
   propios resultados si lo corres dos veces.

## Sobre tus originales

El programa **nunca borra ni modifica un archivo de origen**: solo lee y
escribe copias nuevas en la carpeta de destino. Aun asi, revisa los
resultados antes de borrar nada por tu cuenta.

## Requisitos

- Python 3, y para la ventana: `python3-gi`, `gir1.2-gtk-4.0`, `gir1.2-adw-1`
  (ya vienen en Ubuntu con GNOME). `instalar.sh` avisa si falta alguno.
- El entorno propio (`.venv`) trae Pillow y pillow-heif para leer los `.HEIC`
  del iPhone. Sin pillow-heif todo lo demas funciona igual.

## Archivos

| Archivo | Que es |
|---------|--------|
| `optimizar.py` | El motor. Funciona solo, sin la interfaz. |
| `gui.py` | La ventana (GTK4 / libadwaita). |
| `instalar.sh` / `desinstalar.sh` | Instalacion para el usuario, sin sudo. |
| `recursos/` | Los iconos de la aplicacion. |
