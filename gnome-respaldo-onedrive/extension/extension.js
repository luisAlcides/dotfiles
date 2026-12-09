// Respaldo OneDrive — indicador en la barra superior para el comando
// `respaldo-onedrive`. Lee ~/.cache/respaldo-onedrive/estado.json y stats.json,
// que el script actualiza mientras rclone sube los archivos.

import GObject from 'gi://GObject';
import GLib from 'gi://GLib';
import Gio from 'gi://Gio';
import St from 'gi://St';
import Clutter from 'gi://Clutter';

import {Extension} from 'resource:///org/gnome/shell/extensions/extension.js';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import * as PanelMenu from 'resource:///org/gnome/shell/ui/panelMenu.js';
import * as PopupMenu from 'resource:///org/gnome/shell/ui/popupMenu.js';

const DIR = GLib.build_filenamev([GLib.get_user_cache_dir(), 'respaldo-onedrive']);
const ESTADO = GLib.build_filenamev([DIR, 'estado.json']);
const STATS = GLib.build_filenamev([DIR, 'stats.json']);
const INTERVALO_S = 2;
const MAX_ARCHIVOS = 6;
const ANCHO_BARRA = 280;

const decoder = new TextDecoder();

function leerJSON(ruta) {
    return new Promise(resolve => {
        const archivo = Gio.File.new_for_path(ruta);
        archivo.load_contents_async(null, (f, res) => {
            try {
                const [, bytes] = f.load_contents_finish(res);
                resolve(JSON.parse(decoder.decode(bytes)));
            } catch {
                resolve(null);
            }
        });
    });
}

function tamano(bytes) {
    if (!bytes || bytes < 0) return '0 B';
    const u = ['B', 'KB', 'MB', 'GB', 'TB'];
    let i = 0;
    while (bytes >= 1024 && i < u.length - 1) { bytes /= 1024; i++; }
    return `${bytes.toFixed(i >= 2 ? 1 : 0)} ${u[i]}`;
}

function duracion(seg) {
    if (seg === null || seg === undefined || seg < 0) return '—';
    seg = Math.round(seg);
    if (seg < 60) return `${seg} s`;
    const m = Math.floor(seg / 60);
    if (m < 60) return `${m} min`;
    return `${Math.floor(m / 60)} h ${m % 60} min`;
}

function cuando(epoch) {
    if (!epoch) return '—';
    const d = GLib.DateTime.new_from_unix_local(epoch);
    const hoy = GLib.DateTime.new_now_local();
    const mismoDia = d.get_year() === hoy.get_year() && d.get_day_of_year() === hoy.get_day_of_year();
    return mismoDia ? `hoy ${d.format('%H:%M')}` : d.format('%d/%m %H:%M');
}

function recortar(texto, max = 48) {
    if (texto.length <= max) return texto;
    const nombre = texto.split('/').pop();
    if (nombre.length <= max - 2) return `…/${nombre}`;
    return `…${nombre.slice(-(max - 1))}`;
}

const Indicador = GObject.registerClass(
class Indicador extends PanelMenu.Button {
    _init(ext) {
        super._init(0.0, 'Respaldo OneDrive');
        this._ext = ext;

        const caja = new St.BoxLayout({style_class: 'panel-status-menu-box'});
        this._icono = new St.Icon({icon_name: 'folder-remote-symbolic', style_class: 'system-status-icon'});
        this._etiqueta = new St.Label({text: '', y_align: Clutter.ActorAlign.CENTER, visible: false,
            style_class: 'respaldo-od-etiqueta'});
        caja.add_child(this._icono);
        caja.add_child(this._etiqueta);
        this.add_child(caja);

        // --- Cabecera
        this._titulo = new PopupMenu.PopupMenuItem('', {reactive: false});
        this._titulo.label.add_style_class_name('respaldo-od-titulo');
        this.menu.addMenuItem(this._titulo);

        this._detalle1 = new PopupMenu.PopupMenuItem('', {reactive: false});
        this._detalle2 = new PopupMenu.PopupMenuItem('', {reactive: false});
        for (const it of [this._detalle1, this._detalle2])
            it.label.add_style_class_name('respaldo-od-detalle');

        // --- Barra de progreso
        this._barraItem = new PopupMenu.PopupBaseMenuItem({reactive: false});
        this._barraFondo = new St.Widget({style_class: 'respaldo-od-barra-fondo', width: ANCHO_BARRA});
        this._barraRelleno = new St.Widget({style_class: 'respaldo-od-barra-relleno', width: 0});
        this._barraFondo.add_child(this._barraRelleno);
        this._barraItem.add_child(this._barraFondo);

        this.menu.addMenuItem(this._barraItem);
        this.menu.addMenuItem(this._detalle1);
        this.menu.addMenuItem(this._detalle2);

        // --- Archivos en curso
        this._seccionArchivos = new PopupMenu.PopupMenuSection();
        this.menu.addMenuItem(this._seccionArchivos);

        this.menu.addMenuItem(new PopupMenu.PopupSeparatorMenuItem());

        this._ahora = new PopupMenu.PopupMenuItem('Respaldar ahora');
        this._ahora.connect('activate', () => this._lanzar(
            ['systemctl', '--user', 'start', '--no-block', 'respaldo-onedrive.service']));
        this.menu.addMenuItem(this._ahora);

        const registro = new PopupMenu.PopupMenuItem('Ver registro');
        registro.connect('activate', () => {
            const log = this._estado?.log ?? GLib.build_filenamev([DIR, 'respaldo.log']);
            try {
                Gio.AppInfo.launch_default_for_uri(Gio.File.new_for_path(log).get_uri(), null);
            } catch (e) {
                logError(e, 'respaldo-onedrive: no se pudo abrir el registro');
            }
        });
        this.menu.addMenuItem(registro);

        this._estado = null;
        this._stats = null;
        this._mostrar();
    }

    _lanzar(argv) {
        try {
            Gio.Subprocess.new(argv, Gio.SubprocessFlags.NONE);
        } catch (e) {
            logError(e, 'respaldo-onedrive: no se pudo ejecutar');
        }
    }

    async actualizar() {
        this._estado = await leerJSON(ESTADO);
        this._stats = this._estado?.estado === 'subiendo' ? await leerJSON(STATS) : null;
        this._mostrar();
    }

    _mostrar() {
        const e = this._estado;
        const s = this._stats;
        this._seccionArchivos.removeAll();

        // Sin datos todavía
        if (!e) {
            this._ponerIcono('folder-remote-symbolic', '');
            this._titulo.label.text = 'Respaldo OneDrive';
            this._detalle1.label.text = 'Aún no hay ningún respaldo registrado.';
            this._detalle2.visible = false;
            this._barraItem.visible = false;
            this._ahora.setSensitive(true);
            return;
        }

        if (e.estado === 'subiendo') {
            const total = s?.totalBytes ?? 0;
            const hecho = s?.bytes ?? 0;
            const pct = total > 0 ? Math.floor(hecho * 100 / total) : 0;

            this._ponerIcono('emblem-synchronizing-symbolic', s ? `${pct}%` : '');
            this._titulo.label.text = `Subiendo ${e.carpeta}  (${e.indice} de ${e.total})`;
            this._barraItem.visible = true;
            this._barraRelleno.width = Math.round(ANCHO_BARRA * pct / 100);

            if (s) {
                this._detalle1.label.text = `${tamano(hecho)} de ${tamano(total)}  ·  ${pct}%`;
                const vel = s.speed ? `${tamano(s.speed)}/s` : 'calculando…';
                const eta = s.eta !== null && s.eta !== undefined ? `faltan ${duracion(s.eta)}` : 'revisando archivos…';
                this._detalle2.label.text = `${vel}  ·  ${eta}  ·  ${s.transfers ?? 0} archivos listos`;
                this._detalle2.visible = true;
            } else {
                this._detalle1.label.text = 'Comparando con OneDrive…';
                this._detalle2.visible = false;
            }

            const enCurso = (s?.transferring ?? []).slice(0, MAX_ARCHIVOS);
            if (enCurso.length) {
                const cab = new PopupMenu.PopupMenuItem('Subiendo ahora:', {reactive: false});
                cab.label.add_style_class_name('respaldo-od-subtitulo');
                this._seccionArchivos.addMenuItem(cab);
                for (const t of enCurso) {
                    const it = new PopupMenu.PopupMenuItem(
                        `${recortar(t.name)}  —  ${t.percentage ?? 0}%`, {reactive: false});
                    it.label.add_style_class_name('respaldo-od-archivo');
                    this._seccionArchivos.addMenuItem(it);
                }
            }
            this._ahora.setSensitive(false);

            // Si el script dejó de actualizar hace mucho, probablemente se cortó.
            const ahora = Math.floor(Date.now() / 1000);
            if (!s && ahora - (e.actualizado ?? ahora) > 30 * 60) {
                this._ponerIcono('dialog-warning-symbolic', '');
                this._titulo.label.text = 'El respaldo dejó de responder';
                this._ahora.setSensitive(true);
            }
            return;
        }

        // Terminado (bien o con errores)
        this._barraItem.visible = false;
        this._ahora.setSensitive(true);
        if (e.estado === 'pausado') {
            this._ponerIcono('media-playback-pause-symbolic', '');
            this._titulo.label.text = 'Respaldo en pausa ⏸';
            this._detalle1.label.text = `Pausado ${cuando(e.actualizado)}${e.carpeta ? `  ·  en ${e.carpeta}` : ''}`;
            this._detalle2.label.text = '«Respaldar ahora» continúa donde quedó';
            this._detalle2.visible = true;
            return;
        }
        const dur = (e.actualizado ?? 0) - (e.inicio ?? 0);
        if (e.estado === 'ok') {
            this._ponerIcono('folder-remote-symbolic', '');
            this._titulo.label.text = 'Respaldo al día ✔';
            this._detalle1.label.text = `Último respaldo: ${cuando(e.actualizado)}  (${duracion(dur)})`;
            this._detalle2.label.text = 'Siguiente: hoy o mañana a las 18:00';
            this._detalle2.visible = true;
        } else {
            this._ponerIcono('dialog-warning-symbolic', '');
            this._titulo.label.text = 'El último respaldo tuvo errores ✗';
            this._detalle1.label.text = `${cuando(e.actualizado)}  ·  ${e.fallos || 'error'}`;
            this._detalle2.label.text = 'Abre «Ver registro» para ver el detalle';
            this._detalle2.visible = true;
        }
    }

    _ponerIcono(nombre, texto) {
        this._icono.icon_name = nombre;
        this._etiqueta.text = texto;
        this._etiqueta.visible = texto !== '';
    }
});

export default class RespaldoOneDriveExtension extends Extension {
    enable() {
        this._indicador = new Indicador(this);
        Main.panel.addToStatusArea(this.uuid, this._indicador);
        this._indicador.actualizar();
        this._timer = GLib.timeout_add_seconds(GLib.PRIORITY_DEFAULT, INTERVALO_S, () => {
            this._indicador?.actualizar();
            return GLib.SOURCE_CONTINUE;
        });
    }

    disable() {
        if (this._timer) {
            GLib.source_remove(this._timer);
            this._timer = null;
        }
        this._indicador?.destroy();
        this._indicador = null;
    }
}
