#!/usr/bin/env python3
"""
Optimizador de Imagenes - interfaz grafica (GTK4 / libadwaita).

La ventana solo orquesta: el trabajo pesado lo hace optimizar.py en un
proceso aparte, que reporta su avance en JSON por linea. Asi la interfaz
nunca se congela y se puede cancelar a mitad de camino.
"""

import json
import os
import signal
import subprocess
import sys
import threading
from pathlib import Path

import gi

gi.require_version("Gtk", "4.0")
gi.require_version("Adw", "1")
from gi.repository import Adw, Gdk, Gio, GLib, Gtk  # noqa: E402

BASE = Path(__file__).resolve().parent
MOTOR = BASE / "optimizar.py"
PYTHON = BASE / ".venv" / "bin" / "python"
if not PYTHON.exists():
    PYTHON = Path(sys.executable)

EXTENSIONES = {
    ".jpg", ".jpeg", ".jpe", ".png", ".webp", ".bmp", ".tif", ".tiff",
    ".heic", ".heif", ".avif",
}

PRESETS = [
    ("web", "Equilibrado", "2048 px · JPEG · uso general"),
    ("documento", "Documentos", "2200 px · texto y formularios nitidos"),
    ("max", "Maxima compresion", "1600 px · WebP · WhatsApp y correo"),
    ("alta", "Alta calidad", "3000 px · para imprimir"),
    ("original", "Solo recomprimir", "conserva el tamano original"),
]


def humano(n):
    n = float(n)
    for u in ("B", "KB", "MB", "GB"):
        if n < 1024 or u == "GB":
            return f"{n:.1f} {u}"
        n /= 1024


class Ventana(Adw.ApplicationWindow):
    def __init__(self, app):
        super().__init__(application=app, title="Optimizador de Imagenes")
        self.set_default_size(720, 640)
        self.set_size_request(560, 480)

        self.entradas = []      # rutas elegidas (archivos y/o carpetas)
        self.proceso = None
        self.destino_final = None

        raiz = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        self.set_content(raiz)

        # ---------- barra de titulo ----------
        cabecera = Adw.HeaderBar()
        self.btn_limpiar = Gtk.Button(icon_name="user-trash-symbolic",
                                      tooltip_text="Quitar todo")
        self.btn_limpiar.connect("clicked", self.al_limpiar)
        self.btn_limpiar.set_sensitive(False)
        cabecera.pack_end(self.btn_limpiar)
        raiz.append(cabecera)

        self.aviso = Adw.ToastOverlay()
        raiz.append(self.aviso)
        self.aviso.set_vexpand(True)

        desliz = Gtk.ScrolledWindow(hscrollbar_policy=Gtk.PolicyType.NEVER)
        self.aviso.set_child(desliz)

        caja = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=14,
                       margin_top=16, margin_bottom=18,
                       margin_start=18, margin_end=18)
        caja.set_halign(Gtk.Align.CENTER)
        caja.set_size_request(560, -1)
        desliz.set_child(caja)

        # ---------- zona para soltar imagenes ----------
        self.zona = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)
        self.zona.add_css_class("card")
        self.zona.set_size_request(-1, 132)
        self.zona.set_valign(Gtk.Align.CENTER)

        icono = Gtk.Image.new_from_icon_name("image-x-generic-symbolic")
        icono.set_pixel_size(40)
        icono.set_margin_top(16)
        icono.add_css_class("dim-label")
        self.zona.append(icono)

        self.etq_zona = Gtk.Label(label="Arrastra aqui tus fotos o carpetas")
        self.etq_zona.add_css_class("title-4")
        self.zona.append(self.etq_zona)

        self.etq_detalle = Gtk.Label(label="tambien puedes usar los botones de abajo")
        self.etq_detalle.add_css_class("dim-label")
        self.etq_detalle.set_wrap(True)
        self.etq_detalle.set_justify(Gtk.Justification.CENTER)
        self.etq_detalle.set_margin_bottom(16)
        self.zona.append(self.etq_detalle)

        soltar = Gtk.DropTarget.new(Gdk.FileList, Gdk.DragAction.COPY)
        soltar.connect("drop", self.al_soltar)
        soltar.connect("enter", lambda *_: (self.zona.add_css_class("accent"),
                                            Gdk.DragAction.COPY)[1])
        soltar.connect("leave", lambda *_: self.zona.remove_css_class("accent"))
        self.zona.add_controller(soltar)
        caja.append(self.zona)

        # ---------- botones de seleccion ----------
        fila = Gtk.Box(spacing=10, homogeneous=True)
        b1 = Gtk.Button(child=Adw.ButtonContent(
            label="Agregar imagenes", icon_name="image-x-generic-symbolic"))
        b1.connect("clicked", self.al_elegir_archivos)
        b2 = Gtk.Button(child=Adw.ButtonContent(
            label="Agregar carpetas", icon_name="folder-symbolic"))
        b2.connect("clicked", self.al_elegir_carpetas)
        fila.append(b1)
        fila.append(b2)
        caja.append(fila)

        # ---------- ajustes ----------
        grupo = Adw.PreferencesGroup(title="Ajustes")
        caja.append(grupo)

        self.combo = Adw.ComboRow(title="Calidad")
        modelo = Gtk.StringList()
        for _, nombre, desc in PRESETS:
            modelo.append(f"{nombre} — {desc}")
        self.combo.set_model(modelo)
        self.combo.set_selected(0)
        grupo.add(self.combo)

        self.fila_destino = Adw.ActionRow(title="Guardar en",
                                          subtitle="junto a las originales, en «optimizadas»")
        btn_dest = Gtk.Button(icon_name="folder-open-symbolic",
                              valign=Gtk.Align.CENTER,
                              tooltip_text="Elegir carpeta de destino")
        btn_dest.connect("clicked", self.al_elegir_destino)
        self.fila_destino.add_suffix(btn_dest)
        self.salida = None
        grupo.add(self.fila_destino)

        self.limitar = Adw.ExpanderRow(title="Limitar el peso de cada imagen",
                                       show_enable_switch=True, enable_expansion=False)
        self.kb = Adw.SpinRow.new_with_range(50, 5000, 50)
        self.kb.set_title("Peso maximo")
        self.kb.set_subtitle("en KB por imagen")
        self.kb.set_value(300)
        self.limitar.add_row(self.kb)
        grupo.add(self.limitar)

        self.exif = Adw.SwitchRow(
            title="Conservar metadatos",
            subtitle="fecha, camara y ubicacion GPS de la foto")
        grupo.add(self.exif)

        # ---------- accion ----------
        self.btn_ir = Gtk.Button(label="Optimizar")
        self.btn_ir.add_css_class("suggested-action")
        self.btn_ir.add_css_class("pill")
        self.btn_ir.set_halign(Gtk.Align.CENTER)
        self.btn_ir.set_size_request(200, 42)
        self.btn_ir.set_sensitive(False)
        self.btn_ir.connect("clicked", self.al_optimizar)
        caja.append(self.btn_ir)

        # ---------- progreso ----------
        self.caja_prog = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8)
        self.caja_prog.set_visible(False)
        self.barra = Gtk.ProgressBar(show_text=True)
        self.caja_prog.append(self.barra)
        self.etq_prog = Gtk.Label(label="")
        self.etq_prog.add_css_class("dim-label")
        self.etq_prog.set_ellipsize(3)  # PANGO_ELLIPSIZE_END
        self.caja_prog.append(self.etq_prog)
        self.btn_cancelar = Gtk.Button(label="Cancelar")
        self.btn_cancelar.add_css_class("destructive-action")
        self.btn_cancelar.set_halign(Gtk.Align.CENTER)
        self.btn_cancelar.connect("clicked", self.al_cancelar)
        self.caja_prog.append(self.btn_cancelar)
        caja.append(self.caja_prog)

        # ---------- resultado ----------
        self.resultado = Adw.PreferencesGroup(title="Resultado")
        self.resultado.set_visible(False)
        self.fila_res = Adw.ActionRow()
        self.btn_abrir = Gtk.Button(label="Abrir carpeta", valign=Gtk.Align.CENTER)
        self.btn_abrir.connect("clicked", self.al_abrir_carpeta)
        self.fila_res.add_suffix(self.btn_abrir)
        self.resultado.add(self.fila_res)
        caja.append(self.resultado)

    # ================= seleccion =================
    def agregar(self, rutas):
        nuevas = repetidas = 0
        for r in rutas:
            p = Path(r)
            if not p.exists():
                continue
            if not (p.is_dir() or p.suffix.lower() in EXTENSIONES):
                continue
            real = p.resolve()
            carpetas = [Path(e).resolve() for e in self.entradas
                        if Path(e).is_dir()]
            # ya esta en la lista, o dentro de una carpeta que ya se eligio
            if str(p) in self.entradas or any(
                    real == c or c in real.parents for c in carpetas):
                repetidas += 1
                continue
            if p.is_dir():
                # la carpeta nueva absorbe lo suyo que ya estaba suelto
                self.entradas = [e for e in self.entradas
                                 if real not in Path(e).resolve().parents]
            self.entradas.append(str(p))
            nuevas += 1
        if nuevas == 0 and repetidas:
            self.avisar("Eso ya estaba en la lista")
        elif nuevas == 0 and rutas:
            self.avisar("No se reconocio ninguna imagen en lo que soltaste")
        self.refrescar()

    def contar(self):
        """Cuenta las imagenes reales, mirando dentro de las carpetas."""
        total, peso, tope = 0, 0, 20000
        for e in self.entradas:
            p = Path(e)
            if p.is_file():
                total += 1
                peso += p.stat().st_size
            else:
                for f in p.rglob("*"):
                    if f.is_file() and f.suffix.lower() in EXTENSIONES:
                        total += 1
                        peso += f.stat().st_size
                        if total >= tope:
                            return total, peso, True
        return total, peso, False

    def ruta_corta(self, ruta):
        """~/Pictures/2026/09/05 en vez de la ruta completa."""
        p = Path(ruta)
        try:
            return "~/" + str(p.relative_to(Path.home()))
        except ValueError:
            return str(p)

    def refrescar(self):
        if not self.entradas:
            self.etq_zona.set_label("Arrastra aqui tus fotos o carpetas")
            self.etq_detalle.set_label("tambien puedes usar los botones de abajo")
        else:
            total, peso, truncado = self.contar()
            plural = "imagen" if total == 1 else "imagenes"
            mas = "+" if truncado else ""
            if total:
                self.etq_zona.set_label(f"{total}{mas} {plural}  ·  {humano(peso)}")
            else:
                self.etq_zona.set_label("No se encontraron imagenes")
            origenes = [self.ruta_corta(e) for e in self.entradas[:2]]
            detalle = "  ·  ".join(origenes)
            if len(self.entradas) > 2:
                detalle += f"  ·  y {len(self.entradas) - 2} mas"
            n_carpetas = sum(Path(e).is_dir() for e in self.entradas)
            if n_carpetas and len(self.entradas) > 1:
                detalle += "\ncada carpeta se guarda con su nombre y sus subcarpetas"
            elif n_carpetas:
                detalle += "\nse conservan sus subcarpetas"
            self.etq_detalle.set_label(detalle)
        self.refrescar_destino()
        self.btn_ir.set_sensitive(bool(self.entradas))
        self.btn_limpiar.set_sensitive(bool(self.entradas))

    def al_soltar(self, _destino, valor, _x, _y):
        self.zona.remove_css_class("accent")
        self.agregar([f.get_path() for f in valor.get_files() if f.get_path()])
        return True

    def al_limpiar(self, _b):
        self.entradas.clear()
        self.resultado.set_visible(False)
        self.refrescar()

    def al_elegir_archivos(self, _b):
        filtro = Gtk.FileFilter()
        filtro.set_name("Imagenes")
        for e in sorted(EXTENSIONES):
            filtro.add_pattern("*" + e)
            filtro.add_pattern("*" + e.upper())
        filtros = Gio.ListStore.new(Gtk.FileFilter)
        filtros.append(filtro)
        d = Gtk.FileDialog(title="Elegir imagenes", filters=filtros)
        d.open_multiple(self, None, self._recibir_archivos)

    def _recibir_archivos(self, dialogo, res):
        try:
            lista = dialogo.open_multiple_finish(res)
        except GLib.Error:
            return
        self.agregar([lista.get_item(i).get_path() for i in range(lista.get_n_items())])

    def al_elegir_carpetas(self, _b):
        # se pueden marcar varias a la vez (Ctrl o Shift + clic)
        Gtk.FileDialog(title="Elegir carpetas con imagenes").select_multiple_folders(
            self, None, self._recibir_carpetas)

    def _recibir_carpetas(self, dialogo, res):
        try:
            lista = dialogo.select_multiple_folders_finish(res)
        except GLib.Error:
            return
        self.agregar([lista.get_item(i).get_path() for i in range(lista.get_n_items())])

    def al_elegir_destino(self, _b):
        Gtk.FileDialog(title="Guardar las imagenes optimizadas en").select_folder(
            self, None, self._recibir_destino)

    def _recibir_destino(self, dialogo, res):
        try:
            carpeta = dialogo.select_folder_finish(res)
        except GLib.Error:
            return
        self.salida = carpeta.get_path()
        self.refrescar_destino()

    # ================= trabajo =================
    def calcular_salida(self):
        if self.salida:
            return self.salida
        # por defecto: una carpeta "optimizadas" al lado de lo que se eligio
        primera = Path(self.entradas[0])
        if len(self.entradas) == 1 and primera.is_dir():
            return str(primera / "optimizadas")
        # varias cosas: en la carpeta que las contiene a todas, para que
        # queden optimizadas/<carpeta 1>, optimizadas/<carpeta 2>...
        comun = Path(os.path.commonpath(
            [str(Path(e).resolve().parent) for e in self.entradas]))
        if not os.access(comun, os.W_OK):
            comun = primera.resolve().parent  # p. ej. discos distintos
        return str(comun / "optimizadas")

    def refrescar_destino(self):
        if self.salida:
            self.fila_destino.set_subtitle(self.ruta_corta(self.salida))
        elif self.entradas:
            self.fila_destino.set_subtitle(self.ruta_corta(self.calcular_salida()))
        else:
            self.fila_destino.set_subtitle("junto a las originales, en «optimizadas»")

    def mezcla_con_originales(self, salida):
        """True si el destino cae dentro de una carpeta que contiene originales."""
        try:
            dest = Path(salida).resolve()
        except OSError:
            return False
        for e in self.entradas:
            p = Path(e).resolve()
            origen = p if p.is_dir() else p.parent
            # Una subcarpeta del origen (el destino por defecto) esta bien.
            # El problema es escribir DIRECTAMENTE donde viven los originales.
            if dest == origen or dest in origen.parents:
                return True
        return False

    def al_optimizar(self, _b):
        salida = self.calcular_salida()
        if self.mezcla_con_originales(salida):
            self.preguntar_mezcla(salida)
            return
        self.arrancar(salida)

    def preguntar_mezcla(self, salida):
        """Guardar junto a los originales los deja mezclados y es facil borrar
        el archivo equivocado despues. Se ofrece una subcarpeta aparte."""
        aparte = str(Path(salida) / "optimizadas")
        d = Adw.MessageDialog(
            transient_for=self,
            heading="Se mezclarian con tus fotos originales",
            body=(f"El destino elegido es la misma carpeta donde estan tus "
                  f"originales:\n\n{self.ruta_corta(salida)}\n\n"
                  f"Las copias quedarian revueltas con las originales y luego es "
                  f"facil borrar el archivo equivocado. Se recomienda una "
                  f"subcarpeta aparte."))
        d.add_response("aparte", "Guardar en «optimizadas»")
        d.add_response("igual", "Guardar ahi de todos modos")
        d.set_response_appearance("aparte", Adw.ResponseAppearance.SUGGESTED)
        d.set_response_appearance("igual", Adw.ResponseAppearance.DESTRUCTIVE)
        d.set_default_response("aparte")
        d.set_close_response("aparte")

        def responder(_d, respuesta):
            elegido = aparte if respuesta == "aparte" else salida
            if respuesta == "aparte":
                self.salida = elegido
                self.refrescar_destino()
            self.arrancar(elegido)

        d.connect("response", responder)
        d.present()

    def arrancar(self, salida):
        preset = PRESETS[self.combo.get_selected()][0]

        cmd = [str(PYTHON), "-u", str(MOTOR), *self.entradas,
               "-o", salida, "--preset", preset, "--json", "--sobrescribir"]
        # (--sobrescribir aplica solo a resultados de corridas anteriores en el
        #  destino; el motor nunca escribe sobre un archivo de origen)
        if self.limitar.get_enable_expansion():
            cmd += ["--max-kb", str(int(self.kb.get_value()))]
        if self.exif.get_active():
            cmd.append("--conservar-exif")

        self.btn_ir.set_visible(False)
        self.resultado.set_visible(False)
        self.caja_prog.set_visible(True)
        self.btn_cancelar.set_sensitive(True)
        self.barra.set_fraction(0)
        self.barra.set_text("Preparando…")
        self.etq_prog.set_label("")

        try:
            self.proceso = subprocess.Popen(
                cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                text=True, start_new_session=True)
        except OSError as exc:
            self.terminar_con_error(str(exc))
            return
        threading.Thread(target=self.leer_salida, daemon=True).start()

    def leer_salida(self):
        """Corre en un hilo aparte; devuelve todo al hilo grafico con idle_add."""
        proceso = self.proceso
        for linea in proceso.stdout:
            linea = linea.strip()
            if not linea.startswith("{"):
                continue
            try:
                ev = json.loads(linea)
            except json.JSONDecodeError:
                continue
            GLib.idle_add(self.al_evento, ev)
        errores = proceso.stderr.read()
        codigo = proceso.wait()
        GLib.idle_add(self.al_cerrar_proceso, codigo, errores)

    def al_evento(self, ev):
        tipo = ev.get("evento")
        if tipo == "inicio":
            total = ev["total"]
            self.barra.set_text(f"0 de {total}")
            if ev.get("heic_sin_soporte"):
                self.avisar(f"{ev['heic_sin_soporte']} archivo(s) HEIC sin soporte instalado")
        elif tipo == "archivo":
            n, total = ev["n"], ev["total"]
            self.barra.set_fraction(n / total)
            self.barra.set_text(f"{n} de {total}")
            if ev.get("ok"):
                self.etq_prog.set_label(
                    f"{ev['nombre']}  ·  {humano(ev['antes'])} → "
                    f"{humano(ev['despues'])}  (-{ev['ahorro_pct']}%)")
            else:
                self.etq_prog.set_label(f"{ev['nombre']}: {ev.get('nota', 'error')}")
        elif tipo == "fin":
            self.mostrar_resultado(ev)
        return False

    def mostrar_resultado(self, ev):
        self.destino_final = ev["destino"]
        titulo = f"{ev['ok']} imagenes listas en {ev['segundos']} s"
        if ev["fallidos"]:
            titulo += f"  ·  {ev['fallidos']} con problemas"
        self.fila_res.set_title(titulo)
        self.fila_res.set_subtitle(
            f"{humano(ev['antes'])} → {humano(ev['despues'])}   "
            f"(ahorraste {humano(ev['ahorro'])}, un {ev['ahorro_pct']}%)")
        self.resultado.set_visible(True)
        self.avisar(f"Listo: {ev['ahorro_pct']}% menos de peso")

    def al_cerrar_proceso(self, codigo, errores):
        self.proceso = None
        self.caja_prog.set_visible(False)
        self.btn_ir.set_visible(True)
        if codigo not in (0, -signal.SIGTERM, 128 + signal.SIGTERM):
            self.terminar_con_error(errores.strip() or f"el proceso termino con codigo {codigo}")
        elif errores.strip() and "AVISO" in errores:
            self.avisar(errores.strip().splitlines()[0])
        return False

    def terminar_con_error(self, mensaje):
        self.caja_prog.set_visible(False)
        self.btn_ir.set_visible(True)
        d = Adw.MessageDialog(transient_for=self, heading="No se pudo optimizar",
                              body=mensaje[:600])
        d.add_response("ok", "Entendido")
        d.present()

    def al_cancelar(self, _b):
        if self.proceso:
            self.btn_cancelar.set_sensitive(False)
            self.barra.set_text("Cancelando…")
            try:
                os.killpg(os.getpgid(self.proceso.pid), signal.SIGTERM)
            except (ProcessLookupError, PermissionError):
                self.proceso.terminate()

    def al_abrir_carpeta(self, _b):
        if self.destino_final:
            Gtk.FileLauncher(file=Gio.File.new_for_path(self.destino_final)).launch(
                self, None, None)

    def avisar(self, texto):
        self.aviso.add_toast(Adw.Toast(title=texto, timeout=4))


class App(Adw.Application):
    def __init__(self):
        super().__init__(application_id="io.github.heracle.OptimizadorImagenes",
                         flags=Gio.ApplicationFlags.HANDLES_OPEN)
        self.ventana = None

    def do_activate(self):
        self.abrir_ventana().present()

    def do_open(self, archivos, n, _hint):
        """Permite 'Abrir con...' desde el explorador de archivos."""
        v = self.abrir_ventana()
        v.agregar([f.get_path() for f in archivos if f.get_path()])
        v.present()

    def abrir_ventana(self):
        if not self.ventana:
            self.ventana = Ventana(self)
        return self.ventana


if __name__ == "__main__":
    sys.exit(App().run(sys.argv))
