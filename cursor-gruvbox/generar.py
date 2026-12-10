#!/usr/bin/env python3
"""Genera el tema de cursores «Gruvbox-Arcoiris» (formato Xcursor).

Cada cursor se rellena con un degradado por todos los colores vivos de
Gruvbox (rojo, naranja, amarillo, verde, aqua, azul, púrpura), con borde
#282828 y una sombra suave. «Espera» y «progreso» son animados.

Solo necesita Pillow: el formato Xcursor se escribe a mano, sin xcursorgen.

    python3 generar.py DESTINO      # crea DESTINO/Gruvbox-Arcoiris
"""
import math
import os
import struct
import sys

from PIL import Image, ImageChops, ImageDraw, ImageFilter

NOMBRE = "Gruvbox-Arcoiris"
TAMANOS = (24, 32, 40, 48, 64, 96)  # tamaños nominales que se incluyen
SS = 4  # sobremuestreo para el antialias
FRAMES = 20  # cuadros por vuelta de color
DELAY = 80  # ms por cuadro: una vuelta completa cada 1,6 s

BG = (0x28, 0x28, 0x28)
FG = (0xEB, 0xDB, 0xB2)
ARCOIRIS = [
    (0xFB, 0x49, 0x34),  # rojo
    (0xFE, 0x80, 0x19),  # naranja
    (0xFA, 0xBD, 0x2F),  # amarillo
    (0xB8, 0xBB, 0x26),  # verde
    (0x8E, 0xC0, 0x7C),  # aqua
    (0x83, 0xA5, 0x98),  # azul
    (0xD3, 0x86, 0x9B),  # púrpura
]


# --------------------------------------------------------------- utilidades
def mezcla(t):
    """Color del arcoíris Gruvbox en t, cíclico: 0 y 1 son el mismo rojo."""
    t = (t % 1.0) * len(ARCOIRIS)
    i = int(t) % len(ARCOIRIS)
    f = t - int(t)
    a, b = ARCOIRIS[i], ARCOIRIS[(i + 1) % len(ARCOIRIS)]
    return tuple(round(a[k] + (b[k] - a[k]) * f) for k in range(3))


def degradado(px, angulo=45, caja=None, fase=0.0):
    """Imagen px×px con el arcoíris a lo largo de `angulo` (grados).

    El degradado completo cubre `caja` (la forma), no todo el lienzo: así
    caben los siete colores en cada cursor. `fase` desplaza los colores:
    al ir de 0 a 1 dan una vuelta completa y vuelven al inicio."""
    ang = math.radians(angulo)
    dx, dy = math.cos(ang), math.sin(ang)
    x0, y0, x1, y1 = caja or (0, 0, px, px)
    proy = [x * dx + y * dy for x in (x0, x1) for y in (y0, y1)]
    lo, hi = min(proy), max(proy)
    paso = 4
    peq = Image.new("RGB", (px // paso + 1, px // paso + 1))
    p = peq.load()
    for y in range(peq.height):
        for x in range(peq.width):
            p[x, y] = mezcla(((x * paso) * dx + (y * paso) * dy - lo) / (hi - lo) - fase)
    return peq.resize((px, px), Image.BILINEAR)


def rot(pts, grados, c=(16, 16)):
    a = math.radians(grados)
    ca, sa = math.cos(a), math.sin(a)
    return [(c[0] + (x - c[0]) * ca - (y - c[1]) * sa,
             c[1] + (x - c[0]) * sa + (y - c[1]) * ca) for x, y in pts]


class Lienzo:
    """Dibuja en unidades de una rejilla de 32×32, a escala `px`."""

    def __init__(self, px):
        self.px = px
        self.k = px / 32
        self.mask = Image.new("L", (px, px), 0)
        self.d = ImageDraw.Draw(self.mask)

    def s(self, pts):
        return [(x * self.k, y * self.k) for x, y in pts]

    def poligono(self, pts):
        self.d.polygon(self.s(pts), fill=255)

    def caja(self, x0, y0, x1, y1, r=0):
        self.d.rounded_rectangle(self.s([(x0, y0), (x1, y1)]), r * self.k, fill=255)

    def circulo(self, cx, cy, r, fill=255):
        self.d.ellipse(self.s([(cx - r, cy - r), (cx + r, cy + r)]), fill=fill)

    def linea(self, pts, ancho, fill=255):
        self.d.line(self.s(pts), fill=fill, width=max(1, round(ancho * self.k)), joint="curve")


_BASES = {}


def componer(nominal, dibujar, angulo=45, colores=None, extra=None, fase=0.0):
    """Renderiza un cuadro: sombra + borde oscuro + relleno arcoíris en `fase`."""
    px = nominal * SS
    clave = (id(dibujar), nominal)
    if clave not in _BASES:
        _BASES[clave] = _base(px, dibujar)
    out, mask, brillo = _BASES[clave]
    out = out.copy()
    relleno = colores if colores is not None else degradado(px, angulo, mask.getbbox(), fase)
    if isinstance(relleno, tuple):
        relleno = Image.new("RGB", (px, px), relleno)
    out.paste(relleno, (0, 0), mask)
    out.paste(FG + (255,), (0, 0), brillo)
    if extra:
        extra(out, px)
    return out.resize((nominal, nominal), Image.LANCZOS)


def _base(px, dibujar):
    """Lo que no cambia entre cuadros: sombra, borde, máscara y brillo."""
    lz = Lienzo(px)
    dibujar(lz)
    mask = lz.mask

    borde = max(3, round(px * 0.045)) | 1
    contorno = mask.filter(ImageFilter.MaxFilter(borde))

    out = Image.new("RGBA", (px, px), (0, 0, 0, 0))
    sombra = contorno.filter(ImageFilter.GaussianBlur(px * 0.03))
    sombra = ImageChops.offset(sombra, round(px * 0.02), round(px * 0.03))
    out.paste((0, 0, 0, 255), (0, 0), sombra.point(lambda v: v * 0.35))
    out.paste(BG + (255,), (0, 0), contorno)
    # brillo crema en el borde interior: le da volumen
    interior = mask.filter(ImageFilter.MinFilter(max(3, round(px * 0.03)) | 1))
    brillo = ImageChops.subtract(mask, interior).point(lambda v: v * 0.45)
    return out, mask, brillo


# --------------------------------------------------------------- formas
FLECHA = [(4, 3), (4, 25), (9.3, 20), (12.8, 28.2), (16.4, 26.7), (12.9, 18.8), (20.3, 18.8)]


def flecha(lz):
    lz.poligono(FLECHA)


def mano(lz):
    lz.caja(11, 3, 15.5, 18, 2.25)        # índice
    lz.caja(15, 11, 18.6, 18, 1.8)        # medio
    lz.caja(18.2, 12, 21.8, 18, 1.8)      # anular
    lz.caja(21.4, 13.5, 24.6, 19, 1.6)    # meñique
    lz.caja(10, 15, 24.6, 28.5, 4)        # palma
    lz.poligono([(10.5, 19), (5.5, 14.5), (4, 16.5), (9.5, 25)])  # pulgar
    lz.circulo(4.9, 15.5, 1.6)


def mano_abierta(lz):
    for x0, y0 in ((8.5, 6), (12.2, 4), (15.9, 4.5), (19.6, 7)):
        lz.caja(x0, y0, x0 + 3.4, 18, 1.7)
    lz.caja(8.5, 14, 23, 28.5, 4.5)
    lz.poligono([(9, 21), (3.5, 15.5), (2.5, 18), (9, 27)])
    lz.circulo(3.4, 16.4, 1.5)


def puno(lz):
    for x0 in (8.5, 12.2, 15.9, 19.6):
        lz.caja(x0, 10.5, x0 + 3.4, 17, 1.7)
    lz.caja(8.5, 13, 23, 27.5, 4.5)
    lz.poligono([(9, 19), (5, 16), (4, 18.5), (9, 25)])


def ibeam(lz, vertical=False):
    pts = [(14.8, 5), (17.2, 5), (17.2, 27), (14.8, 27)]
    tapas = [[(10.5, 3), (21.5, 3), (21.5, 5.6), (10.5, 5.6)],
             [(10.5, 26.4), (21.5, 26.4), (21.5, 29), (10.5, 29)]]
    g = 90 if vertical else 0
    lz.poligono(rot(pts, g))
    for t in tapas:
        lz.poligono(rot(t, g))


def cruz(lz):
    lz.caja(14.8, 3, 17.2, 13, 0.8)
    lz.caja(14.8, 19, 17.2, 29, 0.8)
    lz.caja(3, 14.8, 13, 17.2, 0.8)
    lz.caja(19, 14.8, 29, 17.2, 0.8)
    lz.circulo(16, 16, 1.6)


def prohibido(lz):
    lz.circulo(16, 16, 12)
    lz.circulo(16, 16, 8.4, fill=0)
    lz.linea(rot([(16, 5), (16, 27)], 45), 3.6)


DOBLE = [(3, 16), (9.5, 9.5), (9.5, 14), (22.5, 14), (22.5, 9.5), (29, 16),
         (22.5, 22.5), (22.5, 18), (9.5, 18), (9.5, 22.5)]


def doble(grados):
    return lambda lz: lz.poligono(rot(DOBLE, grados))


def mover(lz):
    brazo = [(16, 2.5), (21.5, 8), (17.6, 8), (17.6, 14.4), (14.4, 14.4), (14.4, 8), (10.5, 8)]
    for g in (0, 90, 180, 270):
        lz.poligono(rot(brazo, g))
    lz.caja(14.4, 14.4, 17.6, 17.6)


def giro(frame, total, c=(16, 16), r_ext=12, r_int=7, escala=1.0):
    """Dibuja (fuera de la máscara) un aro con los 7 colores que gira."""

    def extra(out, px):
        k = px / 32 * escala
        cx, cy = c[0] * px / 32, c[1] * px / 32
        d = ImageDraw.Draw(out)
        caja_ext = [cx - r_ext * k, cy - r_ext * k, cx + r_ext * k, cy + r_ext * k]
        caja_borde = [cx - (r_ext + 1.2) * k, cy - (r_ext + 1.2) * k,
                      cx + (r_ext + 1.2) * k, cy + (r_ext + 1.2) * k]
        d.ellipse(caja_borde, fill=BG + (255,))
        base = 360 * frame / total
        seg = 360 / len(ARCOIRIS)
        for i, col in enumerate(ARCOIRIS):
            d.pieslice(caja_ext, base + i * seg, base + (i + 1) * seg + 0.5, fill=col + (255,))
        d.ellipse([cx - r_int * k, cy - r_int * k, cx + r_int * k, cy + r_int * k],
                  fill=BG + (255,))
        ri = r_int - 2.2
        d.ellipse([cx - ri * k, cy - ri * k, cx + ri * k, cy + ri * k], fill=(0, 0, 0, 0))

    return extra


# --------------------------------------------------------------- Xcursor
def escribir_xcursor(ruta, imagenes):
    """imagenes: lista de (nominal, Image RGBA, xhot, yhot, delay_ms)."""
    cab, toc, chunks = 16, 12, []
    pos = cab + toc * len(imagenes)
    tabla = b""
    for nominal, img, xh, yh, delay in imagenes:
        w, h = img.size
        # Xcursor quiere ARGB premultiplicado en little-endian, o sea bytes B,G,R,A
        datos = img.convert("RGBa").tobytes("raw", "BGRa")
        chunk = struct.pack("<IIIIIIIII", 36, 0xFFFD0002, nominal, 1, w, h, xh, yh, delay)
        chunk += bytes(datos)
        tabla += struct.pack("<III", 0xFFFD0002, nominal, pos)
        chunks.append(chunk)
        pos += len(chunk)
    with open(ruta, "wb") as f:
        f.write(b"Xcur" + struct.pack("<III", cab, 0x10000, len(imagenes)))
        f.write(tabla)
        for c in chunks:
            f.write(c)


def cursor(dibujar, hot, angulo=45, colores=None):
    """Cursor con los colores fluyendo en bucle (estático si `colores` es fijo)."""
    def hacer():
        res = []
        cuadros = 1 if colores is not None else FRAMES
        for n in TAMANOS:
            for f in range(cuadros):
                img = componer(n, dibujar, angulo, colores, fase=f / FRAMES)
                res.append((n, img, round(hot[0] * n / 32), round(hot[1] * n / 32),
                            DELAY if cuadros > 1 else 0))
        return res
    return hacer


def animado(con_flecha, frames=FRAMES, delay=DELAY):
    def hacer():
        res = []
        for n in TAMANOS:
            for f in range(frames):
                if con_flecha:
                    img = componer(n, flecha, 45, fase=f / frames,
                                   extra=giro(f, frames, c=(23.5, 24.5), r_ext=6.5, r_int=3.6))
                    hx, hy = 4, 3
                else:
                    img = componer(n, lambda lz: None, extra=giro(f, frames))
                    hx, hy = 16, 16
                res.append((n, img, round(hx * n / 32), round(hy * n / 32), delay))
        return res
    return hacer


# nombre principal -> (generador, alias)
CURSORES = {
    "default": (cursor(flecha, (4, 3)), [
        "left_ptr", "arrow", "top_left_arrow", "context-menu", "help", "question_arrow",
        "whats_this", "left_ptr_help", "copy", "alias", "link", "dnd-copy", "dnd-link",
        "dnd-ask", "dnd-none", "center_ptr", "5c6cd98b3f3ebcb1f9c7f1c204630408",
        "d9ce0ab605698f320427677b458ad60b", "1081e37283d90000800003c07f3ef6bf",
        "6407b0e94181790501fd1e167b474872", "640fb0e74195791501fd1ed57b41487f",
        "3085a0e285430894940527032f8b26df", "a2a266d0498c3104214a47bd64ab0fc8",
        "b66166c04f8c3109214a4fbd64a50fc8"]),
    "pointer": (cursor(mano, (13.2, 3), angulo=70), [
        "hand", "hand1", "hand2", "pointing_hand", "9d800788f1b08800ae810202380a0822",
        "e29285e634086352946a0e7090d73106"]),
    "grab": (cursor(mano_abierta, (15, 14), angulo=70), [
        "openhand", "fleur_hand", "5aca4d189052212118709018842178c0"]),
    "grabbing": (cursor(puno, (15, 18), angulo=70), [
        "closedhand", "dnd-move", "dnd_move", "fcf21c00b30f7e3f83fe0dfd12e71cff",
        "208530c400c041818281048008011002"]),
    "text": (cursor(ibeam, (16, 16), angulo=90), ["xterm", "ibeam"]),
    "vertical-text": (cursor(lambda lz: ibeam(lz, True), (16, 16), angulo=0), []),
    "crosshair": (cursor(cruz, (16, 16)), [
        "cross", "tcross", "cell", "plus", "diamond_cross", "cross_reverse"]),
    "not-allowed": (cursor(prohibido, (16, 16), colores=ARCOIRIS[0]), [
        "no-drop", "forbidden", "crossed_circle", "circle", "dnd-no-drop", "pirate",
        "X_cursor", "03b6e0fcb3499374a867c041f52298f0"]),
    "move": (cursor(mover, (16, 16)), [
        "all-scroll", "fleur", "size_all", "4498f0e0c1937ffe01fd06f973665830",
        "9081237383d90e509aa00f00170e968f"]),
    "ew-resize": (cursor(doble(0), (16, 16), angulo=0), [
        "col-resize", "e-resize", "w-resize", "sb_h_double_arrow", "h_double_arrow",
        "size_hor", "left_side", "right_side", "split_h",
        "14fef782d02440884392942c11205230", "028006030e0e7ebffc7f7070c0600140"]),
    "ns-resize": (cursor(doble(90), (16, 16), angulo=90), [
        "row-resize", "n-resize", "s-resize", "sb_v_double_arrow", "v_double_arrow",
        "size_ver", "top_side", "bottom_side", "split_v", "double_arrow",
        "2870a09082c103050810ffdffffe0204", "00008160000006810000408080010102"]),
    "nwse-resize": (cursor(doble(45), (16, 16)), [
        "nw-resize", "se-resize", "size_fdiag", "top_left_corner", "bottom_right_corner",
        "bd_double_arrow", "c7088f0f3e6c8088236ef8e1e3e70000"]),
    "nesw-resize": (cursor(doble(-45), (16, 16), angulo=-45), [
        "ne-resize", "sw-resize", "size_bdiag", "top_right_corner", "bottom_left_corner",
        "fd_double_arrow", "fcf1c3c7cd4491d801f1e1c78f100000"]),
    "wait": (animado(False), ["watch"]),
    "progress": (animado(True), [
        "left_ptr_watch", "half-busy", "3ecb610c1bf2410f44200f48c40d3599",
        "08e8e1c95fe2fc01f976f1e063a24ccd", "00000000000000020006000e7e9ffc3f"]),
}


def main():
    destino = os.path.join(sys.argv[1] if len(sys.argv) > 1 else ".", NOMBRE)
    cdir = os.path.join(destino, "cursors")
    os.makedirs(cdir, exist_ok=True)
    with open(os.path.join(destino, "index.theme"), "w") as f:
        f.write(f"[Icon Theme]\nName={NOMBRE}\n"
                "Comment=Cursores con todos los colores de Gruvbox\nInherits=Yaru\n")
    with open(os.path.join(destino, "cursor.theme"), "w") as f:
        f.write(f"[Icon Theme]\nName={NOMBRE}\nInherits={NOMBRE}\n")
    for nombre, (hacer, alias) in CURSORES.items():
        escribir_xcursor(os.path.join(cdir, nombre), hacer())
        for a in alias:
            enlace = os.path.join(cdir, a)
            if os.path.lexists(enlace):
                os.remove(enlace)
            os.symlink(nombre, enlace)
        print(f"  {nombre} (+{len(alias)} alias)")
    print(f"Tema creado en {destino}")


if __name__ == "__main__":
    main()
