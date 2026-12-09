#!/usr/bin/env python3
"""
optimizar.py - Reduce el peso de imagenes (fotos de iPhone, camaras, etc.)
en lote, sin perder calidad visual apreciable.

Uso rapido:
    python3 optimizar.py fotos/*.HEIC
    python3 optimizar.py fotos/ -o comprimidas/ --preset web
    python3 optimizar.py fotos/ --max-kb 300
"""

import argparse
import io
import json
import os
import sys
import time
from concurrent.futures import ProcessPoolExecutor, as_completed
from pathlib import Path

from PIL import Image, ImageFilter, ImageOps

# Soporte HEIC/HEIF del iPhone (opcional: pip install pillow-heif)
try:
    import pillow_heif

    pillow_heif.register_heif_opener()
    HEIF_OK = True
except ImportError:
    HEIF_OK = False

EXTENSIONES = {
    ".jpg", ".jpeg", ".jpe", ".png", ".webp", ".bmp", ".tif", ".tiff",
    ".heic", ".heif", ".avif",
}

PRESETS = {
    # nombre:    (lado_max, calidad, formato, submuestreo, nitidez)
    #  submuestreo "4:2:0" pesa menos; "4:4:4" respeta los bordes de color
    #  (texto, tinta de lapicero) a costa de un poco mas de peso.
    "max":      (1600, 72, "webp", "4:2:0", False),  # maxima reduccion
    "web":      (2048, 80, "jpeg", "4:2:0", False),  # equilibrado (defecto)
    "documento":(2200, 78, "jpeg", "4:4:4", True),   # papeles, formularios
    "alta":     (3000, 88, "jpeg", "4:4:4", False),  # conserva mas detalle
    "original": (0,    92, "jpeg", "4:4:4", False),  # solo recomprime
}


def humano(n_bytes: float) -> str:
    for unidad in ("B", "KB", "MB", "GB"):
        if n_bytes < 1024 or unidad == "GB":
            return f"{n_bytes:.1f} {unidad}"
        n_bytes /= 1024


def _dentro(ruta, carpeta):
    """True si `ruta` es `carpeta` o esta en su interior (rutas ya resueltas)."""
    return ruta == carpeta or carpeta in ruta.parents


def _sin_repetir(relativa, usados):
    """Devuelve `relativa`, o una variante "-2", "-3"... si ya esta tomada.

    Se compara sin extension y sin distinguir mayusculas: IMG_1.HEIC e
    IMG_1.JPG terminarian las dos en IMG_1.jpg.
    """
    candidata, n = relativa, 1
    while str(candidata.with_suffix("")).casefold() in usados:
        n += 1
        candidata = relativa.with_name(f"{relativa.stem}-{n}{relativa.suffix}")
    usados.add(str(candidata.with_suffix("")).casefold())
    return candidata


def recolectar(entradas, recursivo=True, excluir=None, plano=False):
    """Expande archivos y carpetas a una lista de (imagen, ruta_relativa).

    La ruta relativa es donde va a quedar cada imagen dentro del destino, y
    reproduce lo que se paso:

      - cada carpeta conserva su nombre y todas sus subcarpetas;
      - los archivos sueltos van a la raiz del destino;
      - si se pasa una sola carpeta (y nada mas), su contenido va directo al
        destino, sin repetir el nombre de la carpeta.

    `excluir` es la carpeta de destino: se ignora todo lo que este dentro,
    para no volver a comprimir los resultados de una corrida anterior.
    """
    excluida = Path(excluir).resolve() if excluir else None

    def fuera_del_destino(f):
        return excluida is None or not _dentro(f.resolve(), excluida)

    def es_imagen(f):
        return f.is_file() and f.suffix.lower() in EXTENSIONES

    # separa carpetas y archivos sueltos, sin repetidos
    carpetas, sueltos, vistos = [], [], set()
    for e in entradas:
        p = Path(e)
        r = p.resolve()
        if r in vistos:
            continue
        if p.is_dir():
            vistos.add(r)
            carpetas.append((p, r))
        elif es_imagen(p):
            vistos.add(r)
            sueltos.append((p, r))

    if recursivo:
        # lo que ya esta dentro de otra carpeta elegida se procesa con ella
        raices = [r for _, r in carpetas]
        carpetas = [(p, r) for p, r in carpetas
                    if not any(r != otra and otra in r.parents for otra in raices)]
        sueltos = [(p, r) for p, r in sueltos
                   if not any(otra in r.parents for otra in raices)]

    con_nombre = len(carpetas) + len(sueltos) > 1
    nombres, usados, vistos, plan = set(), set(), set(), []

    def anotar(f, relativa):
        r = f.resolve()
        if r in vistos or not fuera_del_destino(f):
            return
        vistos.add(r)
        if plano:
            relativa = Path(f.name)
        plan.append((f, _sin_repetir(relativa, usados)))

    for p, r in carpetas:
        prefijo = Path()
        if con_nombre:
            # dos carpetas con el mismo nombre (de sitios distintos) no se mezclan
            nombre, n = r.name or "raiz", 1
            while nombre.casefold() in nombres:
                n += 1
                nombre = f"{r.name or 'raiz'}-{n}"
            nombres.add(nombre.casefold())
            prefijo = Path(nombre)
        for f in sorted(p.glob("**/*" if recursivo else "*")):
            if es_imagen(f):
                anotar(f, prefijo / f.relative_to(p))

    for p, _ in sueltos:
        anotar(p, Path(p.name))

    return plan


def codificar(img, formato, calidad, conservar_exif, exif_bytes,
              submuestreo="4:2:0"):
    """Serializa la imagen en memoria y devuelve los bytes."""
    buf = io.BytesIO()
    opts = {}

    if formato == "jpeg":
        opts = dict(
            format="JPEG",
            quality=calidad,
            optimize=True,
            progressive=True,       # carga progresiva, pesa un poco menos
            subsampling=submuestreo,
        )
    elif formato == "webp":
        opts = dict(format="WEBP", quality=calidad, method=6)
    elif formato == "png":
        opts = dict(format="PNG", optimize=True, compress_level=9)

    if conservar_exif and exif_bytes and formato in ("jpeg", "webp"):
        opts["exif"] = exif_bytes

    img.save(buf, **opts)
    return buf.getvalue()


def buscar_calidad(img, formato, limite_bytes, conservar_exif, exif_bytes,
                   submuestreo="4:2:0", q_min=35, q_max=95):
    """Busqueda binaria de la calidad mas alta que cabe en limite_bytes.

    Devuelve (bytes, calidad, tamano_final). Si ni con la calidad minima
    entra en el limite, reduce las dimensiones hasta lograrlo.
    """
    q_inicial_min = q_min
    mejor = None
    while q_min <= q_max:
        q = (q_min + q_max) // 2
        datos = codificar(img, formato, q, conservar_exif, exif_bytes, submuestreo)
        if len(datos) <= limite_bytes:
            mejor = (datos, q)
            q_min = q + 1
        else:
            q_max = q - 1
    if mejor is not None:
        return mejor + (img.size,)

    # Ni con la calidad minima cabe: hay que achicar la imagen.
    # Se reduce 15% por vuelta hasta entrar en el limite (o llegar a 320 px).
    chica = img
    for _ in range(12):
        ancho, alto = chica.size
        nuevo_lado = max(int(max(ancho, alto) * 0.85), 320)
        chica = chica.copy()
        chica.thumbnail((nuevo_lado, nuevo_lado), Image.LANCZOS)
        datos = codificar(chica, formato, q_inicial_min, conservar_exif, exif_bytes,
                          submuestreo)
        if len(datos) <= limite_bytes:
            # ya cabe: recupera algo de calidad sin pasarse del limite
            lo, hi, top = q_inicial_min, 95, (datos, q_inicial_min)
            while lo <= hi:
                q = (lo + hi) // 2
                d = codificar(chica, formato, q, conservar_exif, exif_bytes, submuestreo)
                if len(d) <= limite_bytes:
                    top, lo = (d, q), q + 1
                else:
                    hi = q - 1
            return top + (chica.size,)
        if max(chica.size) <= 320:
            break
    return (datos, q_inicial_min, chica.size)


def procesar(tarea):
    """Procesa una imagen. Corre en un proceso aparte."""
    (ruta, dir_salida, relativa, lado_max, calidad, formato,
     max_kb, conservar_exif, sobrescribir, submuestreo, nitidez) = tarea

    origen = Path(ruta)
    try:
        peso_ini = origen.stat().st_size

        with Image.open(origen) as im:
            # 1. Aplica la rotacion del EXIF y la elimina: el iPhone guarda las
            #    fotos giradas + una etiqueta de orientacion.
            im = ImageOps.exif_transpose(im)
            exif_bytes = im.info.get("exif") if conservar_exif else None

            # 2. Elige formato de salida
            fmt = formato
            tiene_alfa = im.mode in ("RGBA", "LA") or (
                im.mode == "P" and "transparency" in im.info
            )
            if fmt == "auto":
                fmt = "png" if tiene_alfa else "jpeg"
            if fmt == "jpeg" and tiene_alfa:
                # aplana sobre blanco, JPEG no soporta transparencia
                fondo = Image.new("RGB", im.size, (255, 255, 255))
                fondo.paste(im.convert("RGBA"), mask=im.convert("RGBA").split()[3])
                im = fondo
            elif fmt in ("jpeg", "webp") and im.mode not in ("RGB", "L"):
                im = im.convert("RGB")

            # 3. Redimensiona por el lado mayor (Lanczos = mejor nitidez)
            achicada = bool(lado_max) and max(im.size) > lado_max
            if achicada:
                im.thumbnail((lado_max, lado_max), Image.LANCZOS)

            # 3b. Realce suave: al reducir, el texto y los bordes finos se
            #     ablandan; esto los devuelve sin generar halos visibles.
            if nitidez and achicada:
                im = im.filter(ImageFilter.UnsharpMask(radius=1.0, percent=60,
                                                       threshold=3))

            # 4. Codifica
            if max_kb:
                datos, q_final, (ancho, alto) = buscar_calidad(
                    im, fmt, max_kb * 1024, conservar_exif, exif_bytes,
                    submuestreo
                )
            else:
                datos = codificar(im, fmt, calidad, conservar_exif, exif_bytes,
                                  submuestreo)
                q_final = calidad
                ancho, alto = im.size

        # 5. Ruta de destino
        ext = {"jpeg": ".jpg", "webp": ".webp", "png": ".png"}[fmt]
        destino = Path(dir_salida) / Path(relativa).with_suffix(ext)
        destino.parent.mkdir(parents=True, exist_ok=True)

        if destino.exists() and not sobrescribir:
            return (str(origen), None, peso_ini, 0, "ya existe (usa --sobrescribir)")

        # 6. Si comprimir empeora las cosas, copia el original tal cual
        if len(datos) >= peso_ini and not max_kb:
            destino = destino.with_suffix(origen.suffix.lower())
            destino.write_bytes(origen.read_bytes())
            return (str(origen), str(destino), peso_ini, peso_ini,
                    "copiado (el original ya era mas liviano)")

        destino.write_bytes(datos)
        return (str(origen), str(destino), peso_ini, len(datos),
                f"{ancho}x{alto} {fmt} q{q_final}")

    except Exception as exc:
        return (str(origen), None, 0, 0, f"ERROR: {exc}")


def main():
    ap = argparse.ArgumentParser(
        description="Reduce el tamano de imagenes en lote.",
        formatter_class=argparse.RawDescriptionHelpFormatter,
        epilog="""ejemplos:
  python3 optimizar.py fotos/                     # preset web -> ./optimizadas
  python3 optimizar.py fotos/ --preset max        # maxima compresion (webp)
  python3 optimizar.py fotos/ --preset documento  # papeles/formularios
  python3 optimizar.py fotos/ --max-kb 300        # que ninguna pase de 300 KB
  python3 optimizar.py a.HEIC b.jpg -o salida/
  python3 optimizar.py viaje/ boda/ -o salida/    # -> salida/viaje, salida/boda

Con varias carpetas, cada una conserva su nombre y sus subcarpetas dentro
del destino. Con una sola, su contenido va directo al destino.
""",
    )
    ap.add_argument("entradas", nargs="+", help="archivos y/o carpetas")
    ap.add_argument("-o", "--salida", default="optimizadas",
                    help="carpeta de destino (por defecto: optimizadas)")
    ap.add_argument("-p", "--preset", choices=PRESETS, default="web",
                    help="max | web | documento | alta | original "
                         "(por defecto: web)")
    ap.add_argument("--lado-max", type=int,
                    help="lado mayor en px (0 = no redimensionar)")
    ap.add_argument("-q", "--calidad", type=int, help="calidad 1-100")
    ap.add_argument("-f", "--formato", choices=["jpeg", "webp", "png", "auto"],
                    help="formato de salida")
    ap.add_argument("--max-kb", type=int,
                    help="peso maximo por imagen en KB (ajusta la calidad sola)")
    ap.add_argument("--nitidez", action="store_true",
                    help="realza bordes tras reducir (ideal para texto)")
    ap.add_argument("--sin-nitidez", action="store_true")
    ap.add_argument("--conservar-exif", action="store_true",
                    help="mantiene metadatos (fecha, GPS, camara)")
    ap.add_argument("--sobrescribir", action="store_true")
    ap.add_argument("--plano", action="store_true",
                    help="todo en una sola carpeta, sin subcarpetas")
    ap.add_argument("--no-recursivo", action="store_true")
    ap.add_argument("--json", action="store_true",
                    help="emite el progreso como JSON por linea (para la GUI)")
    ap.add_argument("-j", "--procesos", type=int, default=os.cpu_count(),
                    help="procesos en paralelo")
    args = ap.parse_args()

    lado_max, calidad, formato, submuestreo, nitidez = PRESETS[args.preset]
    if args.nitidez:
        nitidez = True
    if args.sin_nitidez:
        nitidez = False
    if args.lado_max is not None:
        lado_max = args.lado_max
    if args.calidad is not None:
        calidad = args.calidad
    if args.formato is not None:
        formato = args.formato

    plan = recolectar(args.entradas, recursivo=not args.no_recursivo,
                      excluir=args.salida, plano=args.plano)
    if not plan:
        print("No se encontraron imagenes.", file=sys.stderr)
        return 1
    archivos = [f for f, _ in plan]
    # como se muestra cada imagen en el progreso: con su subcarpeta de destino
    visible = {str(f): str(rel.parent / f.name) for f, rel in plan}

    heic = [f for f in archivos if f.suffix.lower() in (".heic", ".heif")]
    if heic and not HEIF_OK:
        print(f"AVISO: hay {len(heic)} archivo(s) HEIC del iPhone y falta el "
              f"soporte HEIC.\n       Instalalo con:  pip install pillow-heif\n",
              file=sys.stderr)

    if args.json:
        print(json.dumps({"evento": "inicio", "total": len(archivos),
                          "preset": args.preset, "destino": args.salida,
                          "heic_sin_soporte": len(heic) if not HEIF_OK else 0}),
              flush=True)
    else:
        print(f"Imagenes: {len(archivos)} | preset: {args.preset} | "
              f"lado max: {lado_max or 'original'} | formato: {formato} | "
              f"destino: {args.salida}\n")

    tareas = [
        (str(f), args.salida, str(rel), lado_max, calidad, formato,
         args.max_kb, args.conservar_exif, args.sobrescribir,
         submuestreo, nitidez)
        for f, rel in plan
    ]

    t0 = time.time()
    total_ini = total_fin = 0
    ok = fallidos = 0

    with ProcessPoolExecutor(max_workers=args.procesos) as pool:
        futuros = [pool.submit(procesar, t) for t in tareas]
        for i, fut in enumerate(as_completed(futuros), 1):
            origen, destino, ini, fin, nota = fut.result()
            nombre = visible.get(origen, Path(origen).name)
            if destino is None:
                fallidos += 1
                if args.json:
                    print(json.dumps({"evento": "archivo", "n": i,
                                      "total": len(archivos), "nombre": nombre,
                                      "ok": False, "nota": nota}), flush=True)
                else:
                    print(f"[{i}/{len(archivos)}] {nombre}: {nota}")
                continue
            ok += 1
            total_ini += ini
            total_fin += fin
            ahorro = (1 - fin / ini) * 100 if ini else 0
            if args.json:
                print(json.dumps({"evento": "archivo", "n": i,
                                  "total": len(archivos), "nombre": nombre,
                                  "ok": True, "antes": ini, "despues": fin,
                                  "ahorro_pct": round(ahorro), "nota": nota}),
                      flush=True)
            else:
                print(f"[{i}/{len(archivos)}] {nombre}: "
                      f"{humano(ini)} -> {humano(fin)}  (-{ahorro:.0f}%)  {nota}")

    if args.json:
        print(json.dumps({
            "evento": "fin", "ok": ok, "fallidos": fallidos,
            "segundos": round(time.time() - t0, 1),
            "antes": total_ini, "despues": total_fin,
            "ahorro": total_ini - total_fin,
            "ahorro_pct": round((1 - total_fin / total_ini) * 100) if total_ini else 0,
            "destino": str(Path(args.salida).resolve()),
        }), flush=True)
        return 0

    print("\n" + "-" * 60)
    print(f"Listos: {ok}   Con problemas: {fallidos}   "
          f"Tiempo: {time.time() - t0:.1f}s")
    if total_ini:
        print(f"Antes:  {humano(total_ini)}")
        print(f"Ahora:  {humano(total_fin)}   "
              f"(ahorro {humano(total_ini - total_fin)}, "
              f"-{(1 - total_fin / total_ini) * 100:.0f}%)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
