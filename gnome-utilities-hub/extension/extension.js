import GObject from 'gi://GObject';
import St from 'gi://St';
import Gio from 'gi://Gio';
import GLib from 'gi://GLib';
import Clutter from 'gi://Clutter';

import {Extension} from 'resource:///org/gnome/shell/extensions/extension.js';
import * as PanelMenu from 'resource:///org/gnome/shell/ui/panelMenu.js';
import * as PopupMenu from 'resource:///org/gnome/shell/ui/popupMenu.js';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import * as Util from 'resource:///org/gnome/shell/misc/util.js';
import * as BoxPointer from 'resource:///org/gnome/shell/ui/boxpointer.js';

const CONFIG_PATH = GLib.build_filenamev([GLib.get_user_config_dir(), 'utilities-hub.json']);

// Roles internos de GNOME Shell que jamás deben forzarse a mostrarse ni aparecer como utilidades
const TRANSIENT_SYSTEM_ROLES = new Set([
    'activities',
    'quickSettings',
    'dateMenu',
    'appMenu',
    'keyboard',
    'a11y',
    'screenRecording',
    'screenSharing',
    'dwellClick',
    'backgroundApps',
]);

const SPECIAL_ROLES = [
    'wifi-hotspot-toggle@heracle.local',
    'ai-usage@heracle.local',
    'appstudy@luisalcides.github.io',
];

function createVerticalBox(params = {}) {
    try {
        return new St.BoxLayout({vertical: true, ...params});
    } catch {
        return new St.BoxLayout({orientation: Clutter.Orientation.VERTICAL, ...params});
    }
}

function isTransientSystemRole(role) {
    if (TRANSIENT_SYSTEM_ROLES.has(role))
        return true;
    if (role.startsWith('/org/gnome/Shell/Extensions/GSConnect/Device/'))
        return true;
    return false;
}

function loadConfig() {
    let cfg = null;
    try {
        const file = Gio.File.new_for_path(CONFIG_PATH);
        if (file.query_exists(null)) {
            const [, contents] = file.load_contents(null);
            const str = new TextDecoder('utf-8').decode(contents);
            cfg = JSON.parse(str);
        }
    } catch {
        // usar configuración por defecto
    }

    if (!cfg || typeof cfg !== 'object' || !cfg.groupedRoles) {
        cfg = {
            groupedRoles: {
                'wifi-hotspot-toggle@heracle.local': true,
                'ai-usage@heracle.local': true,
                'appstudy@luisalcides.github.io': true,
                'appmenu-is-back@fthx': false,
                'gsconnect@andyholmes.github.io': false,
                'live-lockscreen@nick-redwill': false,
            },
        };
    }

    // Limpiar cualquier rol interno del sistema que se hubiera guardado por error
    for (const key of Object.keys(cfg.groupedRoles)) {
        if (isTransientSystemRole(key))
            delete cfg.groupedRoles[key];
    }

    return cfg;
}

function saveConfig(cfg) {
    try {
        const file = Gio.File.new_for_path(CONFIG_PATH);
        const str = JSON.stringify(cfg, null, 2);
        file.replace_contents(
            new TextEncoder().encode(str),
            null,
            false,
            Gio.FileCreateFlags.REPLACE_DESTINATION,
            null
        );
    } catch {
        // ignorar errores de escritura
    }
}

function resolveBin(name) {
    return GLib.find_program_in_path(name)
        ?? GLib.build_filenamev([GLib.get_home_dir(), '.local', 'bin', name]);
}

function runCommand(argv) {
    try {
        Util.spawn(argv);
    } catch (e) {
        console.error(`[UtilitiesHub] Falló al ejecutar ${argv.join(' ')}: ${e.message}`);
    }
}

function findTerminalCommand() {
    for (const term of ['kitty', 'gnome-terminal', 'kgx', 'alacritty', 'wezterm', 'x-terminal-emulator']) {
        const found = GLib.find_program_in_path(term);
        if (found)
            return [found];
    }
    return ['gnome-terminal'];
}

function getIndicatorInfo(role, indicator) {
    const KNOWN_NAMES = {
        'wifi-hotspot-toggle@heracle.local': {title: 'Zona Wi-Fi (Hotspot)', icon: 'network-wireless-hotspot-symbolic'},
        'ai-usage@heracle.local': {title: 'Consumo de IA (Claude / Codex)', icon: 'system-run-symbolic'},
        'appstudy@luisalcides.github.io': {title: 'AppStudy (Tarjetas de estudio)', icon: 'accessories-dictionary-symbolic'},
        'gsconnect@andyholmes.github.io': {title: 'GSConnect (Teléfono móvil)', icon: 'smartphone-symbolic'},
        'appmenu-is-back@fthx': {title: 'Menú de Aplicación (AppMenu)', icon: 'application-x-executable-symbolic'},
        'live-lockscreen@nick-redwill': {title: 'Live Lockscreen', icon: 'system-lock-screen-symbolic'},
        'tiling-assistant@leleat-on-github': {title: 'Tiling Assistant', icon: 'view-grid-symbolic'},
    };

    if (role.includes('rclone_onedrive'))
        return {title: 'OneDrive (Rclone)', icon: 'folder-remote-symbolic'};
    if (role.includes('blueman'))
        return {title: 'Bluetooth (Blueman)', icon: 'bluetooth-active-symbolic'};
    if (role.includes('Nvidia-prime'))
        return {title: 'NVIDIA Prime', icon: 'video-display-symbolic'};

    let title = KNOWN_NAMES[role]?.title ?? null;
    let iconName = KNOWN_NAMES[role]?.icon ?? null;

    if (!title && indicator?.accessible_name)
        title = indicator.accessible_name;

    function searchChildren(actor) {
        if (!actor)
            return;
        if (!iconName && actor instanceof St.Icon && actor.icon_name)
            iconName = actor.icon_name;
        if (!title && actor instanceof St.Label && actor.text && actor.text.trim().length > 0)
            title = actor.text.trim();
        if (actor.get_children) {
            for (const child of actor.get_children())
                searchChildren(child);
        }
    }
    searchChildren(indicator);

    if (!title) {
        title = role.split('@')[0]
            .replace(/^appindicator-legacy:/, '')
            .replace(/^appindicator-[^/]*\//, '')
            .replace(/[-_:/]/g, ' ')
            .trim()
            .replace(/\b\w/g, l => l.toUpperCase());
    }
    if (!iconName)
        iconName = 'application-x-executable-symbolic';

    return {title, iconName};
}

function getAiWindowPct(state, targetLabel = '5h') {
    if (!state || !state.ok || !Array.isArray(state.windows))
        return null;
    const w = state.windows.find(x => x.label === targetLabel) ?? state.windows[0];
    if (!w || typeof w.pct !== 'number')
        return null;
    const now = Math.floor(Date.now() / 1000);
    if (w.resetPassed || (typeof w.resetsAt === 'number' && w.resetsAt <= now))
        return 0;
    return Math.max(0, Math.min(100, Math.round(w.pct)));
}

function pctLevelClass(pct) {
    if (pct === null)
        return 'lvl-unknown';
    if (pct >= 80)
        return 'lvl-crit';
    if (pct >= 50)
        return 'lvl-warn';
    return 'lvl-ok';
}

const UtilitiesHubIndicator = GObject.registerClass(
class UtilitiesHubIndicator extends PanelMenu.Button {
    _init(uuid) {
        super._init(0.5, 'Utilities Hub', false);

        this._uuid = uuid;
        this._destroyed = false;
        this._hiddenByUs = new Set();
        this._config = loadConfig();
        saveConfig(this._config);
        this._needsRebuild = false;

        // 1. Botón en la barra superior con resumen compacto de estados activos
        const box = new St.BoxLayout({
            style_class: 'panel-status-indicators-box utilities-hub-box',
            y_align: Clutter.ActorAlign.CENTER,
        });
        this._icon = new St.Icon({
            icon_name: 'applications-utilities-symbolic',
            style_class: 'system-status-icon utilities-hub-icon',
            y_align: Clutter.ActorAlign.CENTER,
        });
        this._label = new St.Label({
            text: 'Utilidades',
            style_class: 'utilities-hub-panel-label',
            y_align: Clutter.ActorAlign.CENTER,
        });
        this._panelBadges = new St.BoxLayout({
            style_class: 'utilities-hub-panel-badges',
            y_align: Clutter.ActorAlign.CENTER,
        });
        box.add_child(this._icon);
        box.add_child(this._label);
        box.add_child(this._panelBadges);
        this.add_child(box);

        // 2. Clase CSS del menú y construcción inicial
        this.menu.box.add_style_class_name('utilities-hub-menu');
        this._buildMenu();

        // 3. Sincronizar al abrir el menú
        this.menu.connect('open-state-changed', (_m, isOpen) => {
            if (isOpen) {
                if (this._needsRebuild) {
                    this._needsRebuild = false;
                    this._buildMenu();
                }
                this._syncAll();
            } else if (this._needsRebuild) {
                this._needsRebuild = false;
                this._buildMenu();
            }
        });

        // 4. Temporizador de sincronización periódica
        this._timerId = GLib.timeout_add_seconds(GLib.PRIORITY_DEFAULT, 4, () => {
            this._syncAll();
            return GLib.SOURCE_CONTINUE;
        });

        this._syncAll();
    }

    _getManageableRoles() {
        return Object.keys(Main.panel.statusArea).filter(role => {
            if (role === this._uuid)
                return false;
            if (isTransientSystemRole(role))
                return false;
            return Boolean(Main.panel.statusArea[role]);
        });
    }

    _isRoleGrouped(role) {
        if (isTransientSystemRole(role))
            return false;
        return Boolean(this._config.groupedRoles[role]);
    }

    _setRoleGrouped(role, grouped, rebuildImmediate = true) {
        if (isTransientSystemRole(role))
            return;
        this._config.groupedRoles[role] = grouped;
        saveConfig(this._config);
        this._syncVisibility();
        this._syncPanelBadges();
        if (rebuildImmediate) {
            this._buildMenu();
            this._syncAll();
        } else {
            this._needsRebuild = true;
            this._updateSubtitleCount();
        }
    }

    _openExternalIndicatorMenu(role) {
        const ind = Main.panel.statusArea[role];
        if (!ind || !ind.menu)
            return;
        this.menu.close();
        const actor = ind.container ?? ind;
        actor.visible = true;
        ind.menu.open(BoxPointer.PopupAnimation.FULL);

        ind.menu.connectObject('open-state-changed', (_m, isOpen) => {
            if (!isOpen) {
                ind.menu.disconnectObject(this);
                if (this._isRoleGrouped(role)) {
                    actor.visible = false;
                    this._hiddenByUs.add(role);
                }
            }
        }, this);
    }

    _updateSubtitleCount() {
        if (!this._subtitleLabel)
            return;
        const manageable = this._getManageableRoles();
        const groupedCount = manageable.filter(r => this._isRoleGrouped(r)).length;
        this._subtitleLabel.text = groupedCount === 1
            ? '1 utilidad agrupada en este panel'
            : `${groupedCount} utilidades agrupadas en este panel`;
    }

    _buildMenu() {
        this.menu.removeAll();
        this._hotspotSwitch = null;
        this._hotspotBadge = null;
        this._hotspotStatusLabel = null;
        this._hotspotCopyBtn = null;
        this._claudeValLabel = null;
        this._codexValLabel = null;
        this._studyBadge = null;
        this._studyStatsLabel = null;

        // ── Encabezado ──
        const headerItem = new PopupMenu.PopupBaseMenuItem({reactive: false, can_focus: false});
        const headerRow = new St.BoxLayout({x_expand: true, y_align: Clutter.ActorAlign.CENTER});
        const headerBox = createVerticalBox({x_expand: true, style_class: 'utilities-hub-header-box'});
        const title = new St.Label({
            text: 'Centro de Utilidades',
            style_class: 'utilities-hub-header-title',
        });
        this._subtitleLabel = new St.Label({
            text: '',
            style_class: 'utilities-hub-subtitle',
        });
        this._updateSubtitleCount();
        headerBox.add_child(title);
        headerBox.add_child(this._subtitleLabel);
        headerRow.add_child(headerBox);
        headerItem.add_child(headerRow);
        this.menu.addMenuItem(headerItem);

        // ── Tarjetas de utilidades agrupadas ──
        let hasGroupedItems = false;

        // 1. Tarjeta Zona Wi-Fi (Hotspot)
        if (this._isRoleGrouped('wifi-hotspot-toggle@heracle.local') &&
            Main.panel.statusArea['wifi-hotspot-toggle@heracle.local']) {
            hasGroupedItems = true;
            this._buildHotspotCard();
        }

        // 2. Tarjeta Consumo de IA (Claude / Codex)
        if (this._isRoleGrouped('ai-usage@heracle.local') &&
            Main.panel.statusArea['ai-usage@heracle.local']) {
            hasGroupedItems = true;
            this._buildAiCard();
        }

        // 3. Tarjeta AppStudy
        if (this._isRoleGrouped('appstudy@luisalcides.github.io') &&
            Main.panel.statusArea['appstudy@luisalcides.github.io']) {
            hasGroupedItems = true;
            this._buildStudyCard();
        }

        // 4. Otras extensiones agrupadas por el usuario
        for (const role of this._getManageableRoles()) {
            if (SPECIAL_ROLES.includes(role))
                continue;
            if (!this._isRoleGrouped(role))
                continue;

            hasGroupedItems = true;
            const ind = Main.panel.statusArea[role];
            const info = getIndicatorInfo(role, ind);

            const item = new PopupMenu.PopupMenuItem(info.title);
            const icon = new St.Icon({
                icon_name: info.iconName,
                style_class: 'popup-menu-icon',
            });
            item.insert_child_at_index(icon, 0);
            item.connect('activate', () => this._openExternalIndicatorMenu(role));
            this.menu.addMenuItem(item);
        }

        if (!hasGroupedItems) {
            const emptyItem = new PopupMenu.PopupMenuItem(
                'Todas las utilidades están sueltas en la barra superior',
                {reactive: false}
            );
            emptyItem.label.style_class = 'utilities-hub-subtitle';
            this.menu.addMenuItem(emptyItem);
        }

        this.menu.addMenuItem(new PopupMenu.PopupSeparatorMenuItem());

        // ── Accesos rápidos del sistema ──
        const toolsItem = new PopupMenu.PopupBaseMenuItem({reactive: false, can_focus: false});
        const toolsBox = new St.BoxLayout({x_expand: true, style_class: 'utilities-hub-tools-row'});

        const addToolButton = (label, onClick) => {
            const btn = new St.Button({
                label,
                style_class: 'utilities-hub-tool-btn',
                x_expand: true,
            });
            btn.connect('clicked', () => {
                this.menu.close();
                onClick();
            });
            toolsBox.add_child(btn);
        };

        addToolButton('📊 Monitor', () => runCommand(['gnome-system-monitor']));
        addToolButton('💻 Terminal', () => runCommand(findTerminalCommand()));

        const btFixer = resolveBin('bluetooth-audio-fixer');
        if (GLib.file_test(btFixer, GLib.FileTest.IS_EXECUTABLE))
            addToolButton('🎧 Audio BT', () => runCommand([btFixer]));

        addToolButton('⚙️ Ajustes', () => runCommand(['gnome-control-center']));

        toolsItem.add_child(toolsBox);
        this.menu.addMenuItem(toolsItem);

        this.menu.addMenuItem(new PopupMenu.PopupSeparatorMenuItem());

        // ── Submenú para elegir qué agrupar o soltar en la barra ──
        this._buildSelectorSubmenu();
    }

    _buildHotspotCard() {
        const item = new PopupMenu.PopupBaseMenuItem({reactive: false, can_focus: false});
        item.add_style_class_name('utilities-hub-card-item');
        const card = createVerticalBox({style_class: 'utilities-hub-card', x_expand: true});

        const header = new St.BoxLayout({style_class: 'utilities-hub-card-header', x_expand: true});
        header.add_child(new St.Icon({
            icon_name: 'network-wireless-hotspot-symbolic',
            style_class: 'utilities-hub-card-icon',
            y_align: Clutter.ActorAlign.CENTER,
        }));
        header.add_child(new St.Label({
            text: 'Zona Wi-Fi (Hotspot)',
            style_class: 'utilities-hub-card-title',
            x_expand: true,
            y_align: Clutter.ActorAlign.CENTER,
        }));
        this._hotspotBadge = new St.Label({
            text: 'INACTIVO',
            style_class: 'utilities-hub-badge inactive',
            y_align: Clutter.ActorAlign.CENTER,
        });
        header.add_child(this._hotspotBadge);
        card.add_child(header);

        this._hotspotStatusLabel = new St.Label({
            text: 'Estado: Comprobando…',
            style_class: 'utilities-hub-stat',
        });
        card.add_child(this._hotspotStatusLabel);

        const actions = new St.BoxLayout({style_class: 'utilities-hub-card-actions', x_expand: true});
        this._hotspotToggleBtn = new St.Button({
            label: 'Encender',
            style_class: 'utilities-hub-action-btn primary',
            x_expand: true,
        });
        this._hotspotToggleBtn.connect('clicked', () => {
            const h = Main.panel.statusArea['wifi-hotspot-toggle@heracle.local'];
            const nextState = !(h && h._isActive);
            this._toggleHotspot(nextState);
        });
        actions.add_child(this._hotspotToggleBtn);

        this._hotspotCopyBtn = new St.Button({
            label: 'Copiar clave',
            style_class: 'utilities-hub-action-btn',
            x_expand: true,
        });
        this._hotspotCopyBtn.connect('clicked', () => {
            const h = Main.panel.statusArea['wifi-hotspot-toggle@heracle.local'];
            if (h && h._password) {
                St.Clipboard.get_default().set_text(St.ClipboardType.CLIPBOARD, h._password);
                Main.notify('Zona Wi-Fi (Hotspot)', 'Contraseña copiada al portapapeles');
            }
        });
        actions.add_child(this._hotspotCopyBtn);

        const openBtn = new St.Button({
            label: 'Detalles',
            style_class: 'utilities-hub-action-btn',
        });
        openBtn.connect('clicked', () => this._openExternalIndicatorMenu('wifi-hotspot-toggle@heracle.local'));
        actions.add_child(openBtn);

        card.add_child(actions);
        item.add_child(card);
        this.menu.addMenuItem(item);
    }

    _buildAiCard() {
        const item = new PopupMenu.PopupBaseMenuItem({reactive: false, can_focus: false});
        item.add_style_class_name('utilities-hub-card-item');
        const card = createVerticalBox({style_class: 'utilities-hub-card', x_expand: true});

        const header = new St.BoxLayout({style_class: 'utilities-hub-card-header', x_expand: true});
        header.add_child(new St.Icon({
            icon_name: 'system-run-symbolic',
            style_class: 'utilities-hub-card-icon',
            y_align: Clutter.ActorAlign.CENTER,
        }));
        header.add_child(new St.Label({
            text: 'Consumo de IA',
            style_class: 'utilities-hub-card-title',
            x_expand: true,
            y_align: Clutter.ActorAlign.CENTER,
        }));

        const refreshBtn = new St.Button({
            label: '↻',
            style_class: 'utilities-hub-mini-btn',
            y_align: Clutter.ActorAlign.CENTER,
        });
        refreshBtn.connect('clicked', () => {
            const ai = Main.panel.statusArea['ai-usage@heracle.local'];
            if (ai && typeof ai._refreshAll === 'function')
                ai._refreshAll();
            this._syncAi();
        });
        header.add_child(refreshBtn);

        const openBtn = new St.Button({
            label: 'Detalles',
            style_class: 'utilities-hub-action-btn',
            y_align: Clutter.ActorAlign.CENTER,
        });
        openBtn.connect('clicked', () => this._openExternalIndicatorMenu('ai-usage@heracle.local'));
        header.add_child(openBtn);
        card.add_child(header);

        const claudeRow = new St.BoxLayout({style_class: 'utilities-hub-ai-row', x_expand: true});
        claudeRow.add_child(new St.Label({
            text: '✳ Claude Code',
            style_class: 'utilities-hub-ai-name provider-claude',
            x_expand: true,
            y_align: Clutter.ActorAlign.CENTER,
        }));
        this._claudeValLabel = new St.Label({
            text: '—',
            style_class: 'utilities-hub-ai-val lvl-unknown',
            y_align: Clutter.ActorAlign.CENTER,
        });
        claudeRow.add_child(this._claudeValLabel);
        card.add_child(claudeRow);

        const codexRow = new St.BoxLayout({style_class: 'utilities-hub-ai-row', x_expand: true});
        codexRow.add_child(new St.Label({
            text: '◇ ChatGPT / Codex',
            style_class: 'utilities-hub-ai-name provider-codex',
            x_expand: true,
            y_align: Clutter.ActorAlign.CENTER,
        }));
        this._codexValLabel = new St.Label({
            text: '—',
            style_class: 'utilities-hub-ai-val lvl-unknown',
            y_align: Clutter.ActorAlign.CENTER,
        });
        codexRow.add_child(this._codexValLabel);
        card.add_child(codexRow);

        item.add_child(card);
        this.menu.addMenuItem(item);
    }

    _buildStudyCard() {
        const item = new PopupMenu.PopupBaseMenuItem({reactive: false, can_focus: false});
        item.add_style_class_name('utilities-hub-card-item');
        const card = createVerticalBox({style_class: 'utilities-hub-card', x_expand: true});

        const header = new St.BoxLayout({style_class: 'utilities-hub-card-header', x_expand: true});
        header.add_child(new St.Icon({
            icon_name: 'accessories-dictionary-symbolic',
            style_class: 'utilities-hub-card-icon',
            y_align: Clutter.ActorAlign.CENTER,
        }));
        header.add_child(new St.Label({
            text: 'AppStudy',
            style_class: 'utilities-hub-card-title',
            x_expand: true,
            y_align: Clutter.ActorAlign.CENTER,
        }));
        this._studyBadge = new St.Label({
            text: 'Al día',
            style_class: 'utilities-hub-badge inactive',
            y_align: Clutter.ActorAlign.CENTER,
        });
        header.add_child(this._studyBadge);
        card.add_child(header);

        this._studyStatsLabel = new St.Label({
            text: 'Repasos espaciados listos',
            style_class: 'utilities-hub-stat',
        });
        card.add_child(this._studyStatsLabel);

        const actions = new St.BoxLayout({style_class: 'utilities-hub-card-actions', x_expand: true});
        const studyNowBtn = new St.Button({
            label: 'Estudiar ahora',
            style_class: 'utilities-hub-action-btn primary',
            x_expand: true,
        });
        studyNowBtn.connect('clicked', () => {
            this.menu.close();
            runCommand([resolveBin('appstudy'), '--popup']);
        });
        actions.add_child(studyNowBtn);

        const openAppBtn = new St.Button({
            label: 'Abrir App',
            style_class: 'utilities-hub-action-btn',
            x_expand: true,
        });
        openAppBtn.connect('clicked', () => {
            this.menu.close();
            runCommand([resolveBin('appstudy')]);
        });
        actions.add_child(openAppBtn);

        const openPanelBtn = new St.Button({
            label: 'Detalles',
            style_class: 'utilities-hub-action-btn',
        });
        openPanelBtn.connect('clicked', () => this._openExternalIndicatorMenu('appstudy@luisalcides.github.io'));
        actions.add_child(openPanelBtn);

        card.add_child(actions);
        item.add_child(card);
        this.menu.addMenuItem(item);
    }

    _buildSelectorSubmenu() {
        const selectorSub = new PopupMenu.PopupSubMenuMenuItem('⚙️ Configurar utilidades agrupadas', true);
        selectorSub.icon.icon_name = 'preferences-system-symbolic';

        const descItem = new PopupMenu.PopupMenuItem(
            'Activa para agrupar dentro de este menú, o desactiva para mostrar en la barra:',
            {reactive: false}
        );
        descItem.label.style_class = 'utilities-hub-subtitle';
        selectorSub.menu.addMenuItem(descItem);
        selectorSub.menu.addMenuItem(new PopupMenu.PopupSeparatorMenuItem());

        const roles = this._getManageableRoles();

        for (const role of roles) {
            const ind = Main.panel.statusArea[role];
            if (!ind)
                continue;

            const info = getIndicatorInfo(role, ind);
            const isGrouped = this._isRoleGrouped(role);

            const switchItem = new PopupMenu.PopupSwitchMenuItem(info.title, isGrouped);
            const icon = new St.Icon({
                icon_name: info.iconName,
                style_class: 'popup-menu-icon',
            });
            switchItem.insert_child_at_index(icon, 0);

            switchItem.connect('toggled', (_item, state) => {
                // No reconstruir el menú entero mientras el submenú está abierto
                this._setRoleGrouped(role, state, false);
            });

            selectorSub.menu.addMenuItem(switchItem);
        }

        selectorSub.menu.addMenuItem(new PopupMenu.PopupSeparatorMenuItem());

        const btnAgruparPrincipales = new PopupMenu.PopupMenuItem('📦 Agrupar utilidades principales (Hotspot, IA, AppStudy)');
        btnAgruparPrincipales.connect('activate', () => {
            for (const role of roles)
                this._config.groupedRoles[role] = SPECIAL_ROLES.includes(role);
            saveConfig(this._config);
            this._syncVisibility();
            this._buildMenu();
            this._syncAll();
        });
        selectorSub.menu.addMenuItem(btnAgruparPrincipales);

        const btnSoltarTodo = new PopupMenu.PopupMenuItem('🔓 Mostrar todas sueltas en la barra');
        btnSoltarTodo.connect('activate', () => {
            for (const role of roles)
                this._config.groupedRoles[role] = false;
            saveConfig(this._config);
            this._syncVisibility();
            this._buildMenu();
            this._syncAll();
        });
        selectorSub.menu.addMenuItem(btnSoltarTodo);

        this.menu.addMenuItem(selectorSub);
    }

    _toggleHotspot(targetState) {
        const h = Main.panel.statusArea['wifi-hotspot-toggle@heracle.local'];
        if (h && typeof h._toggleHotspot === 'function') {
            h._toggleHotspot(targetState);
        } else if (targetState) {
            runCommand(['nmcli', 'device', 'wifi', 'hotspot']);
        } else {
            runCommand(['nmcli', 'connection', 'down', 'Hotspot']);
        }
        GLib.timeout_add_seconds(GLib.PRIORITY_DEFAULT, 1, () => {
            this._syncHotspot();
            this._syncPanelBadges();
            return GLib.SOURCE_REMOVE;
        });
    }

    _syncHotspot() {
        if (!this._hotspotBadge)
            return;
        const h = Main.panel.statusArea['wifi-hotspot-toggle@heracle.local'];
        if (!h) {
            this._hotspotStatusLabel.text = 'Extensión no disponible';
            return;
        }
        const isActive = Boolean(h._isActive);
        const ssid = h._ssid || h._connectionName || 'Hotspot';
        const clients = h._connectedCount || 0;

        if (isActive) {
            this._hotspotBadge.text = 'ACTIVO';
            this._hotspotBadge.style_class = 'utilities-hub-badge active';
            this._hotspotStatusLabel.text = `Red «${ssid}» · ${clients} ${clients === 1 ? 'dispositivo' : 'dispositivos'}`;
            this._hotspotToggleBtn.label = 'Apagar';
        } else {
            this._hotspotBadge.text = 'INACTIVO';
            this._hotspotBadge.style_class = 'utilities-hub-badge inactive';
            this._hotspotStatusLabel.text = `Red configurada: «${ssid}»`;
            this._hotspotToggleBtn.label = 'Encender';
        }
        if (this._hotspotCopyBtn)
            this._hotspotCopyBtn.visible = Boolean(h._password);
    }

    _syncAi() {
        if (!this._claudeValLabel)
            return;
        const ai = Main.panel.statusArea['ai-usage@heracle.local'];
        if (!ai)
            return;

        const formatState = state => {
            if (!state || !state.ok)
                return {text: '—', cls: 'lvl-unknown'};
            const pct5h = getAiWindowPct(state, '5h');
            const pctWeek = getAiWindowPct(state, 'Semana');
            const mainText = pct5h === null ? '—' : `${pct5h}% (5h)`;
            const weekText = pctWeek !== null ? ` · ${pctWeek}% (7d)` : '';
            return {
                text: `${mainText}${weekText}`,
                cls: pctLevelClass(pct5h),
            };
        };

        const claude = formatState(ai._claudeState);
        this._claudeValLabel.text = claude.text;
        this._claudeValLabel.style_class = `utilities-hub-ai-val ${claude.cls}`;

        const codex = formatState(ai._codexState);
        this._codexValLabel.text = codex.text;
        this._codexValLabel.style_class = `utilities-hub-ai-val ${codex.cls}`;
    }

    _syncStudy() {
        if (!this._studyBadge)
            return;
        const s = Main.panel.statusArea['appstudy@luisalcides.github.io'];
        if (!s)
            return;

        const countText = s._cuenta?.text?.trim() ?? '';
        const hoyText = s._hoy?._valor?.text ?? '0';
        const rachaText = s._racha?._valor?.text ?? '0 d';

        if (countText && countText !== '?' && Number(countText) > 0) {
            this._studyBadge.text = `${countText} pendientes`;
            this._studyBadge.style_class = 'utilities-hub-badge warn';
        } else {
            this._studyBadge.text = 'Al día';
            this._studyBadge.style_class = 'utilities-hub-badge active';
        }
        this._studyStatsLabel.text = `Hoy: ${hoyText} repasadas · Racha: ${rachaText}`;
    }

    _syncPanelBadges() {
        if (!this._panelBadges)
            return;
        this._panelBadges.destroy_all_children();

        // Si Hotspot está agrupado y encendido, mostrar indicador en la barra
        if (this._isRoleGrouped('wifi-hotspot-toggle@heracle.local')) {
            const h = Main.panel.statusArea['wifi-hotspot-toggle@heracle.local'];
            if (h && h._isActive) {
                this._panelBadges.add_child(new St.Label({
                    text: '📡',
                    style_class: 'utilities-hub-panel-chip',
                    y_align: Clutter.ActorAlign.CENTER,
                }));
            }
        }

        // Si AI Usage está agrupado, mostrar resumen compacto en el propio botón de Utilidades
        if (this._isRoleGrouped('ai-usage@heracle.local')) {
            const ai = Main.panel.statusArea['ai-usage@heracle.local'];
            if (ai) {
                const cPct = getAiWindowPct(ai._claudeState, '5h');
                const xPct = getAiWindowPct(ai._codexState, '5h');
                if (cPct !== null) {
                    this._panelBadges.add_child(new St.Label({
                        text: `✳${cPct}%`,
                        style_class: `utilities-hub-panel-chip ${pctLevelClass(cPct)}`,
                        y_align: Clutter.ActorAlign.CENTER,
                    }));
                }
                if (xPct !== null) {
                    this._panelBadges.add_child(new St.Label({
                        text: `◇${xPct}%`,
                        style_class: `utilities-hub-panel-chip ${pctLevelClass(xPct)}`,
                        y_align: Clutter.ActorAlign.CENTER,
                    }));
                }
            }
        }

        // Si AppStudy está agrupado y tiene tarjetas pendientes, mostrar contador
        if (this._isRoleGrouped('appstudy@luisalcides.github.io')) {
            const s = Main.panel.statusArea['appstudy@luisalcides.github.io'];
            const due = s?._cuenta?.text?.trim();
            if (due && due !== '?' && Number(due) > 0) {
                this._panelBadges.add_child(new St.Label({
                    text: `📚${due}`,
                    style_class: 'utilities-hub-panel-chip lvl-warn',
                    y_align: Clutter.ActorAlign.CENTER,
                }));
            }
        }
    }

    _syncVisibility() {
        for (const role of Object.keys(Main.panel.statusArea)) {
            if (role === this._uuid)
                continue;
            const ind = Main.panel.statusArea[role];
            if (!ind)
                continue;

            const actor = ind.container ?? ind;

            // Nunca tocar indicadores internos/transitorios del sistema (ej. screenRecording, a11y, dwellClick)
            if (isTransientSystemRole(role)) {
                if (this._hiddenByUs.has(role))
                    this._hiddenByUs.delete(role);
                continue;
            }

            const isGrouped = this._isRoleGrouped(role);
            if (isGrouped) {
                // No ocultar si su menú está abierto temporalmente desde el Hub
                if (!ind.menu?.isOpen) {
                    actor.visible = false;
                    this._hiddenByUs.add(role);
                }
            } else if (this._hiddenByUs.has(role)) {
                // Solo restaurar visibilidad si fuimos nosotros quienes lo ocultamos
                actor.visible = true;
                this._hiddenByUs.delete(role);
            }
        }
    }

    _syncAll() {
        if (this._destroyed)
            return;
        this._syncHotspot();
        this._syncAi();
        this._syncStudy();
        this._syncVisibility();
        this._syncPanelBadges();
    }

    destroy() {
        this._destroyed = true;
        if (this._timerId) {
            GLib.Source.remove(this._timerId);
            this._timerId = null;
        }

        // Restaurar únicamente los indicadores que fueron ocultados por Utilities Hub
        for (const role of this._hiddenByUs) {
            const ind = Main.panel.statusArea[role];
            if (ind) {
                const actor = ind.container ?? ind;
                actor.visible = true;
            }
        }
        this._hiddenByUs.clear();

        super.destroy();
    }
});

export default class UtilitiesHubExtension extends Extension {
    enable() {
        this._indicator = new UtilitiesHubIndicator(this.uuid);
        Main.panel.addToStatusArea(this.uuid, this._indicator, 0, 'right');
    }

    disable() {
        this._indicator?.destroy();
        this._indicator = null;
    }
}
