// AI Usage — cuánto llevas consumido de tus límites de Claude y ChatGPT.
//
// Barra:  ✳ 31%   ◇ 54%      (la ventana de 5h de cada servicio)
// Menú:   ambas ventanas con barra, el reset y, si el dato es de fichero,
//         su antigüedad.

import GObject from 'gi://GObject';
import St from 'gi://St';
import GLib from 'gi://GLib';
import Clutter from 'gi://Clutter';
import Pango from 'gi://Pango';

import {Extension} from 'resource:///org/gnome/shell/extensions/extension.js';
import * as PanelMenu from 'resource:///org/gnome/shell/ui/panelMenu.js';
import * as PopupMenu from 'resource:///org/gnome/shell/ui/popupMenu.js';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';

import {Gio, Soup} from './lib/gio-async.js';
import {readCodexUsage} from './lib/codex.js';
import {readClaudeUsage} from './lib/claude.js';
import {level, clampPct, fmtDuration, fmtAge, secondsUntil} from './lib/util.js';

// Codex se lee de disco (barato). Claude sale por red, así que va más espaciado.
const REFRESH_CODEX_SEC = 60;
const REFRESH_CLAUDE_SEC = 300;
const TICK_SEC = 30;            // solo repinta las cuentas atrás

const CLAUDE_SYMBOL = '✳';
const CHATGPT_SYMBOL = '◇';

/** Barra continua dibujada a la anchura disponible, incluido 0 % real. */
function usageBar(pct) {
    const area = new St.DrawingArea({
        style_class: 'ai-usage-progress',
        x_expand: true,
        accessible_name: pct === null ? 'Consumo desconocido' : `${pct}% consumido`,
    });
    area.connect('repaint', actor => {
        const [width, height] = actor.get_surface_size();
        const cr = actor.get_context();
        const rounded = (w, color) => {
            if (w <= 0 || height <= 0)
                return;
            const r = Math.min(height / 2, w / 2);
            cr.newSubPath();
            cr.arc(w - r, r, r, -Math.PI / 2, 0);
            cr.arc(w - r, height - r, r, 0, Math.PI / 2);
            cr.arc(r, height - r, r, Math.PI / 2, Math.PI);
            cr.arc(r, r, r, Math.PI, Math.PI * 1.5);
            cr.closePath();
            cr.setSourceRGBA(...color);
            cr.fill();
        };
        rounded(width, [1, 1, 1, 0.09]);
        const colors = {ok: [0.60, 0.73, 0.42, 1], warn: [0.90, 0.76, 0.52, 1],
            crit: [0.89, 0.41, 0.46, 1], unknown: [0.55, 0.55, 0.60, 1]};
        rounded(width * (pct ?? 0) / 100, colors[level(pct)]);
        cr.$dispose();
    });
    return area;
}

function resetDuration(seconds) {
    if (seconds < 86400)
        return fmtDuration(seconds);
    const days = Math.floor(seconds / 86400);
    const hours = Math.floor((seconds % 86400) / 3600);
    return `${days}d ${hours}h`;
}

function createVerticalBox(params = {}) {
    try {
        return new St.BoxLayout({vertical: true, ...params});
    } catch {
        return new St.BoxLayout({orientation: Clutter.Orientation.VERTICAL, ...params});
    }
}

/** Tarjeta de un proveedor, con reinicio independiente para cada límite. */
class ProviderBlock {
    constructor(title, symbol, provider) {
        this.item = new PopupMenu.PopupBaseMenuItem({reactive: false, can_focus: false});
        this.item.add_style_class_name('ai-usage-card-item');
        const box = createVerticalBox({
            style_class: 'ai-usage-card', x_expand: true,
        });
        const header = new St.BoxLayout({style_class: 'ai-usage-card-header', x_expand: true});
        header.add_child(new St.Label({text: symbol,
            style_class: `ai-usage-provider-icon provider-${provider}`,
            y_align: Clutter.ActorAlign.CENTER}));
        header.add_child(new St.Label({text: title, style_class: 'ai-usage-title',
            y_align: Clutter.ActorAlign.CENTER}));
        this._plan = new St.Label({text: '', style_class: 'ai-usage-plan',
            x_expand: true, x_align: Clutter.ActorAlign.END,
            y_align: Clutter.ActorAlign.CENTER});
        header.add_child(this._plan);
        box.add_child(header);
        this._rows = createVerticalBox({
            style_class: 'ai-usage-windows', x_expand: true});
        box.add_child(this._rows);
        this._foot = new St.Label({text: '', style_class: 'ai-usage-foot'});
        this._foot.clutter_text.line_wrap = true;
        this._foot.clutter_text.line_wrap_mode = Pango.WrapMode.WORD_CHAR;
        this._foot.clutter_text.ellipsize = Pango.EllipsizeMode.NONE;
        box.add_child(this._foot);
        this.item.add_child(box);
    }

    update(state) {
        this._rows.destroy_all_children();
        this._rows.visible = Boolean(state?.ok);
        this._foot.style_class = 'ai-usage-foot';
        if (!state || !state.ok) {
            this._plan.text = state ? 'Sin conexión' : 'Conectando';
            this._foot.text = state?.reason ?? 'Consultando tu consumo…';
            if (state)
                this._foot.add_style_class_name('ai-usage-error');
            return;
        }
        this._plan.text = state.plan ? String(state.plan) : 'Conectado';
        for (const w of state.windows) {
            const pct = clampPct(w.pct);
            const row = createVerticalBox({
                style_class: 'ai-usage-window', x_expand: true});
            const heading = new St.BoxLayout({x_expand: true});
            heading.add_child(new St.Label({
                text: w.label === '5h' ? 'Últimas 5 horas' : w.label,
                style_class: 'ai-usage-wlabel', y_align: Clutter.ActorAlign.CENTER}));
            heading.add_child(new St.Label({text: pct === null ? '—' : `${pct}%`,
                style_class: `ai-usage-pct lvl-${level(pct)}`,
                x_expand: true, x_align: Clutter.ActorAlign.END}));
            row.add_child(heading);
            row.add_child(usageBar(pct));
            const left = secondsUntil(w.resetsAt);
            row.add_child(new St.Label({
                text: left === null ? 'Reinicio no disponible' : left > 0
                    ? `Se reinicia en ${resetDuration(left)}` : 'Esperando datos del nuevo período',
                style_class: 'ai-usage-reset'}));
            this._rows.add_child(row);
        }
        const age = Math.floor(Date.now() / 1000) - (state.observedAt ?? 0);
        this._foot.text = state.observedAt && age > 90
            ? `Actualizado ${fmtAge(age)}` : 'Actualizado ahora';
    }
}

const AiUsageIndicator = GObject.registerClass(
class AiUsageIndicator extends PanelMenu.Button {
    _init() {
        super._init(0.5, 'AI Usage', false);

        this._cancellable = new Gio.Cancellable();
        this._session = new Soup.Session({timeout: 15});
        this._claudeState = null;
        this._codexState = null;

        // ── barra superior ──
        const box = new St.BoxLayout({
            style_class: 'ai-usage-panel',
            y_align: Clutter.ActorAlign.CENTER,
        });
        this._claudeChip = this._makeChip(CLAUDE_SYMBOL, 'claude');
        this._codexChip = this._makeChip(CHATGPT_SYMBOL, 'codex');
        box.add_child(this._claudeChip.box);
        box.add_child(this._codexChip.box);
        this.add_child(box);

        // ── menú ──
        this.menu.box.add_style_class_name('ai-usage-menu');
        const heading = new PopupMenu.PopupBaseMenuItem({reactive: false, can_focus: false});
        const headingBox = createVerticalBox({
            style_class: 'ai-usage-heading'});
        headingBox.add_child(new St.Label({text: 'Tu consumo de IA', style_class: 'ai-usage-heading-title'}));
        headingBox.add_child(new St.Label({text: 'Límites de uso de tus asistentes', style_class: 'ai-usage-subtitle'}));
        heading.add_child(headingBox);
        this.menu.addMenuItem(heading);
        this._claudeBlock = new ProviderBlock('Claude', CLAUDE_SYMBOL, 'claude');
        this._codexBlock = new ProviderBlock('Codex', CHATGPT_SYMBOL, 'codex');
        this.menu.addMenuItem(this._claudeBlock.item);
        this.menu.addMenuItem(this._codexBlock.item);
        this.menu.addMenuItem(new PopupMenu.PopupSeparatorMenuItem());

        const refreshItem = new PopupMenu.PopupImageMenuItem('Actualizar ahora', 'view-refresh-symbolic');
        refreshItem.connect('activate', () => this._refreshAll());
        this.menu.addMenuItem(refreshItem);

        this.menu.connect('open-state-changed', (_m, open) => {
            if (open)
                this._refreshAll();
        });

        this._render();
        this._refreshAll();
        this._startTimers();
    }

    _makeChip(symbol, provider) {
        const box = new St.BoxLayout({style_class: 'ai-usage-chip'});
        box.add_child(new St.Label({
            text: symbol,
            style_class: `ai-usage-sym provider-${provider}`,
            y_align: Clutter.ActorAlign.CENTER,
        }));
        const val = new St.Label({
            text: '—',
            style_class: 'ai-usage-val',
            y_align: Clutter.ActorAlign.CENTER,
        });
        box.add_child(val);
        return {box, val};
    }

    _startTimers() {
        this._timers = [
            GLib.timeout_add_seconds(GLib.PRIORITY_DEFAULT, REFRESH_CODEX_SEC, () => {
                this._refreshCodex();
                return GLib.SOURCE_CONTINUE;
            }),
            GLib.timeout_add_seconds(GLib.PRIORITY_DEFAULT, REFRESH_CLAUDE_SEC, () => {
                this._refreshClaude();
                return GLib.SOURCE_CONTINUE;
            }),
            GLib.timeout_add_seconds(GLib.PRIORITY_DEFAULT, TICK_SEC, () => {
                this._render();
                return GLib.SOURCE_CONTINUE;
            }),
        ];
    }

    _refreshAll() {
        this._refreshCodex();
        this._refreshClaude();
    }

    async _refreshCodex() {
        try {
            this._codexState = await readCodexUsage(this._cancellable);
        } catch (e) {
            if (e instanceof Gio.IOErrorEnum && e.code === Gio.IOErrorEnum.CANCELLED)
                return;
            this._codexState = {ok: false, reason: `Error leyendo Codex: ${e.message}`};
        }
        this._render();
    }

    async _refreshClaude() {
        try {
            this._claudeState = await readClaudeUsage(this._session, this._cancellable);
        } catch (e) {
            if (e instanceof Gio.IOErrorEnum && e.code === Gio.IOErrorEnum.CANCELLED)
                return;
            this._claudeState = {ok: false, reason: `Error consultando Claude: ${e.message}`};
        }
        this._render();
    }

    _render() {
        if (this._destroyed)
            return;
        this._setChip(this._claudeChip, this._claudeState);
        this._setChip(this._codexChip, this._codexState);
        this._claudeBlock.update(this._claudeState);
        this._codexBlock.update(this._codexState);
    }

    _setChip(chip, state) {
        if (!state || !state.ok) {
            chip.val.text = '—';
            chip.val.style_class = 'ai-usage-val lvl-unknown';
            return;
        }
        // En la barra enseñamos la ventana corta, que es la que se agota antes.
        const w = state.windows.find(x => x.label === '5h') ?? state.windows[0];
        const pct = clampPct(w?.pct);
        chip.val.text = pct === null ? '—' : `${pct}%`;
        chip.val.style_class = `ai-usage-val lvl-${level(w?.pct)}`;
    }

    destroy() {
        this._destroyed = true;
        for (const id of this._timers ?? [])
            GLib.Source.remove(id);
        this._timers = null;

        this._cancellable?.cancel();
        this._cancellable = null;

        this._session?.abort();
        this._session = null;

        super.destroy();
    }
});

export default class AiUsageExtension extends Extension {
    enable() {
        this._indicator = new AiUsageIndicator();
        Main.panel.addToStatusArea(this.uuid, this._indicator, 0, 'right');
    }

    disable() {
        this._indicator?.destroy();
        this._indicator = null;
    }
}
