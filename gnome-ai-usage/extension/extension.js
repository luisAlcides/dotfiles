// AI Usage — cuánto llevas consumido de tus límites de Claude y ChatGPT / Codex.
//
// Barra:  ✳ 6%   ◇ 0%      (la ventana de 5h de cada servicio)
// Menú:   ambas ventanas con barra continua, cuenta atrás de reinicio y
//         antigüedad de la última lectura.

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
import {level, clampPct, fmtDuration, fmtAge, secondsUntil, fmtPlan} from './lib/util.js';

// Codex se lee de disco (barato). Claude sale por red, así que va más espaciado.
const REFRESH_CODEX_SEC = 45;
const REFRESH_CLAUDE_SEC = 240;
const TICK_SEC = 30;            // repinta las cuentas atrás

const CLAUDE_SYMBOL = '✳';
const CHATGPT_SYMBOL = '◇';

// Gruvbox Light, los mismos tonos que .lvl-* en stylesheet.css (RGBA 0-1 para Cairo)
const hex = h => [1, 3, 5].map(i => parseInt(h.slice(i, i + 2), 16) / 255).concat(1);
const BAR_TRACK = hex('#d5c4a1');
const BAR_COLORS = {
    ok: hex('#79740e'),
    warn: hex('#b57614'),
    crit: hex('#9d0006'),
    unknown: hex('#665c54'),
};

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
        rounded(width, BAR_TRACK);
        const fillRatio = Math.max(0, Math.min(1, (pct ?? 0) / 100));
        if (fillRatio > 0)
            rounded(Math.max(height, width * fillRatio), BAR_COLORS[level(pct)]);
        cr.$dispose();
    });
    return area;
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
            style_class: 'ai-usage-card',
            x_expand: true,
        });
        const header = new St.BoxLayout({style_class: 'ai-usage-card-header', x_expand: true});
        header.add_child(new St.Label({
            text: symbol,
            style_class: `ai-usage-provider-icon provider-${provider}`,
            y_align: Clutter.ActorAlign.CENTER,
        }));
        header.add_child(new St.Label({
            text: title,
            style_class: 'ai-usage-title',
            y_align: Clutter.ActorAlign.CENTER,
        }));
        this._plan = new St.Label({
            text: '',
            style_class: 'ai-usage-plan',
            x_expand: true,
            x_align: Clutter.ActorAlign.END,
            y_align: Clutter.ActorAlign.CENTER,
        });
        header.add_child(this._plan);
        box.add_child(header);
        this._rows = createVerticalBox({
            style_class: 'ai-usage-windows',
            x_expand: true,
        });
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
            this._plan.text = state ? 'Sin conexión' : 'Conectando…';
            this._foot.text = state?.reason ?? 'Consultando tu consumo…';
            if (state)
                this._foot.add_style_class_name('ai-usage-error');
            return;
        }
        this._plan.text = fmtPlan(state.plan) ?? 'Conectado';
        for (const w of state.windows) {
            const left = secondsUntil(w.resetsAt);
            const expired = Boolean(w.resetPassed) || (left !== null && left <= 0);
            const effectivePct = expired ? 0 : clampPct(w.pct);
            const row = createVerticalBox({
                style_class: 'ai-usage-window',
                x_expand: true,
            });
            const heading = new St.BoxLayout({x_expand: true});
            const labelText = w.label === '5h'
                ? 'Ventana de 5 horas'
                : w.label === 'Semana'
                    ? 'Ventana semanal (7 días)'
                    : w.label;
            heading.add_child(new St.Label({
                text: labelText,
                style_class: 'ai-usage-wlabel',
                y_align: Clutter.ActorAlign.CENTER,
            }));
            heading.add_child(new St.Label({
                text: effectivePct === null ? '—' : `${effectivePct}%`,
                style_class: `ai-usage-pct lvl-${level(effectivePct)}`,
                x_expand: true,
                x_align: Clutter.ActorAlign.END,
                y_align: Clutter.ActorAlign.CENTER,
            }));
            row.add_child(heading);
            row.add_child(usageBar(effectivePct));

            let resetText = 'Reinicio no disponible';
            if (expired)
                resetText = 'Período reiniciado (0% en la ventana actual)';
            else if (left !== null && left > 0)
                resetText = `Se reinicia en ${fmtDuration(left)}`;

            row.add_child(new St.Label({
                text: resetText,
                style_class: 'ai-usage-reset',
            }));
            this._rows.add_child(row);
        }
        const age = Math.floor(Date.now() / 1000) - (state.observedAt ?? 0);
        this._foot.text = state.observedAt && age > 90
            ? `Última lectura ${fmtAge(age)}`
            : 'Actualizado ahora mismo';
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
        this._isRefreshing = false;

        // ── barra superior ──
        const box = new St.BoxLayout({
            style_class: 'panel-status-indicators-box ai-usage-panel',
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
            style_class: 'ai-usage-heading',
            x_expand: true,
        });
        headingBox.add_child(new St.Label({
            text: 'Consumo de IA',
            style_class: 'ai-usage-heading-title',
        }));
        headingBox.add_child(new St.Label({
            text: 'Límites en tiempo real de Claude Code y ChatGPT Codex',
            style_class: 'ai-usage-subtitle',
        }));
        heading.add_child(headingBox);
        this.menu.addMenuItem(heading);

        this._claudeBlock = new ProviderBlock('Claude Code', CLAUDE_SYMBOL, 'claude');
        this._codexBlock = new ProviderBlock('ChatGPT / Codex', CHATGPT_SYMBOL, 'codex');
        this.menu.addMenuItem(this._claudeBlock.item);
        this.menu.addMenuItem(this._codexBlock.item);
        this.menu.addMenuItem(new PopupMenu.PopupSeparatorMenuItem());

        this._refreshItem = new PopupMenu.PopupImageMenuItem('Actualizar ahora', 'view-refresh-symbolic');
        this._refreshItem.connect('activate', () => {
            this._refreshAll();
        });
        this.menu.addMenuItem(this._refreshItem);

        this.menu.connect('open-state-changed', (_m, open) => {
            if (open)
                this._refreshAll();
        });

        this._render();
        this._refreshAll();
        this._startTimers();
    }

    _makeChip(symbol, provider) {
        const box = new St.BoxLayout({
            style_class: 'ai-usage-chip',
            y_align: Clutter.ActorAlign.CENTER,
        });
        box.add_child(new St.Label({
            text: symbol,
            style_class: `ai-usage-sym provider-${provider}`,
            y_align: Clutter.ActorAlign.CENTER,
        }));
        const val = new St.Label({
            text: '—',
            style_class: 'ai-usage-val lvl-unknown',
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

    async _refreshAll() {
        if (this._isRefreshing || this._destroyed)
            return;
        this._isRefreshing = true;
        if (this._refreshItem)
            this._refreshItem.label.text = 'Actualizando…';
        await Promise.allSettled([
            this._refreshCodex(),
            this._refreshClaude(),
        ]);
        this._isRefreshing = false;
        if (!this._destroyed && this._refreshItem)
            this._refreshItem.label.text = 'Actualizar ahora';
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
        // En la barra enseñamos la ventana corta (5h), teniendo en cuenta si ya se reinició.
        const w = state.windows.find(x => x.label === '5h') ?? state.windows[0];
        const left = secondsUntil(w?.resetsAt);
        const expired = Boolean(w?.resetPassed) || (left !== null && left <= 0);
        const pct = expired ? 0 : clampPct(w?.pct);
        chip.val.text = pct === null ? '—' : `${pct}%`;
        chip.val.style_class = `ai-usage-val lvl-${level(pct)}`;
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
