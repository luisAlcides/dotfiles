//    App Menu Is Back
//    GNOME Shell extension
//    @fthx 2025
//
//    Modificada para GNOME 50: GNOME quitó el botón 'appMenu' de panel.js, que la
//    versión original solo reactivaba. Aquí el botón es propio y usa la clase
//    AppMenu que GNOME Shell sigue incluyendo (ui/appMenu.js).


import Clutter from 'gi://Clutter';
import GObject from 'gi://GObject';
import Shell from 'gi://Shell';
import St from 'gi://St';

import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import * as PanelMenu from 'resource:///org/gnome/shell/ui/panelMenu.js';
import {AppMenu} from 'resource:///org/gnome/shell/ui/appMenu.js';

const ROLE = 'appmenu-is-back@fthx';
const ICON_SIZE = 16;


const AppMenuButton = GObject.registerClass(
class AppMenuIsBackButton extends PanelMenu.Button {
    _init() {
        super._init(0.0, 'App menu', true);

        this._app = null;

        const box = new St.BoxLayout({
            style_class: 'panel-status-menu-box',
            style: 'spacing: 6px;',
        });
        this._iconBin = new St.Bin({y_align: Clutter.ActorAlign.CENTER});
        this._label = new St.Label({y_align: Clutter.ActorAlign.CENTER});
        box.add_child(this._iconBin);
        box.add_child(this._label);
        this.add_child(box);
        this.label_actor = this._label;

        this.setMenu(new AppMenu(this));

        this._tracker = Shell.WindowTracker.get_default();
        this._tracker.connectObject('notify::focus-app',
            () => this._sync(), this);
        Shell.AppSystem.get_default().connectObject('app-state-changed',
            () => this._sync(), this);
        global.window_manager.connectObject('switch-workspace',
            () => this._sync(), this);
        Main.overview.connectObject(
            'showing', () => this._sync(),
            'hidden', () => this._sync(), this);

        this._sync();
    }

    _findApp() {
        const app = this._tracker.focus_app;
        const workspace = global.workspace_manager.get_active_workspace();
        return app?.is_on_workspace(workspace) ? app : null;
    }

    _sync() {
        // Con el menú abierto el foco pasa al panel: conservar la app actual
        const app = this._findApp() ?? (this.menu.isOpen ? this._app : null);

        if (app !== this._app) {
            this._app = app;
            this.menu.setApp(app);
            this._iconBin.child = app?.create_icon_texture(ICON_SIZE) ?? null;
            this._label.text = app?.get_name() ?? '';
        }

        this.container.visible = app !== null && !Main.overview.visible;
    }
});


export default class AppMenuIsBackExtension {
    enable() {
        this._button = new AppMenuButton();
        // Justo después de "Actividades"
        Main.panel.addToStatusArea(ROLE, this._button, 1, 'left');
        this._button._sync();
    }

    disable() {
        this._button?.destroy();
        this._button = null;
    }
}
