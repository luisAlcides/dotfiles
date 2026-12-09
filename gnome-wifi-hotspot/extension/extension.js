import GObject from 'gi://GObject';
import St from 'gi://St';
import GLib from 'gi://GLib';
import Gio from 'gi://Gio';
import Clutter from 'gi://Clutter';
import NM from 'gi://NM';

import {Extension} from 'resource:///org/gnome/shell/extensions/extension.js';
import * as PanelMenu from 'resource:///org/gnome/shell/ui/panelMenu.js';
import * as PopupMenu from 'resource:///org/gnome/shell/ui/popupMenu.js';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';

function runSubprocess(args, cancellable, callback) {
    try {
        const proc = Gio.Subprocess.new(
            args,
            Gio.SubprocessFlags.STDOUT_PIPE | Gio.SubprocessFlags.STDERR_PIPE
        );
        proc.communicate_utf8_async(null, cancellable, (p, res) => {
            try {
                const [, stdout, stderr] = p.communicate_utf8_finish(res);
                const ok = p.get_successful();
                if (callback) {
                    callback(
                        stdout ? stdout.trim() : '',
                        ok ? null : (stderr ? stderr.trim() : 'Command failed')
                    );
                }
            } catch (e) {
                if (e instanceof Gio.IOErrorEnum && e.code === Gio.IOErrorEnum.CANCELLED)
                    return;
                if (callback)
                    callback(null, e.message);
            }
        });
    } catch (e) {
        if (callback)
            callback(null, e.message);
    }
}

function createVerticalBox(params = {}) {
    try {
        return new St.BoxLayout({vertical: true, ...params});
    } catch {
        return new St.BoxLayout({orientation: Clutter.Orientation.VERTICAL, ...params});
    }
}

const HotspotIndicator = GObject.registerClass(
class HotspotIndicator extends PanelMenu.Button {
    _init() {
        super._init(0.0, 'Wi-Fi Hotspot', false);

        this._cancellable = new Gio.Cancellable();
        this._destroyed = false;
        this._isActive = false;
        this._hotspotConn = null;
        this._ssid = 'Hotspot';
        this._connectionName = 'Hotspot';
        this._password = '';
        this._showPassword = false;
        this._connectedCount = 0;
        this._activeIface = null;
        this._isBusy = false;
        this._updatingSwitch = false;

        // Contenedor en la barra superior
        const box = new St.BoxLayout({
            style_class: 'panel-status-indicators-box hotspot-panel-box',
            y_align: Clutter.ActorAlign.CENTER,
        });

        this._icon = new St.Icon({
            icon_name: 'network-wireless-hotspot-symbolic',
            style_class: 'system-status-icon hotspot-icon-inactive',
            y_align: Clutter.ActorAlign.CENTER,
        });
        this._panelCountLabel = new St.Label({
            text: '',
            style_class: 'hotspot-panel-count',
            y_align: Clutter.ActorAlign.CENTER,
            visible: false,
        });
        box.add_child(this._icon);
        box.add_child(this._panelCountLabel);
        this.add_child(box);

        // Construir menú
        this.menu.box.add_style_class_name('hotspot-menu');
        this._buildMenu();

        // Inicializar cliente NetworkManager
        try {
            this._nmClient = NM.Client.new(this._cancellable);
            this._nmSignals = [
                this._nmClient.connect('notify::active-connections', () => this._syncState()),
                this._nmClient.connect('connection-added', () => this._syncState()),
                this._nmClient.connect('connection-removed', () => this._syncState()),
            ];
        } catch (e) {
            console.error(`[HotspotIndicator] Error inicializando NM.Client: ${e.message}`);
        }

        // Comprobación periódica (cada 5 segundos)
        this._timerId = GLib.timeout_add_seconds(GLib.PRIORITY_DEFAULT, 5, () => {
            this._syncState();
            if (this._isActive)
                this._fetchConnectedClients();
            return GLib.SOURCE_CONTINUE;
        });

        this.menu.connect('open-state-changed', (_m, isOpen) => {
            if (isOpen) {
                this._syncState();
                this._fetchPassword();
                this._fetchConnectedClients();
            } else {
                // Al cerrar el menú, volver a ocultar la contraseña por privacidad
                this._showPassword = false;
                this._updatePasswordLabel();
            }
        });

        this._syncState();
        this._fetchPassword();
    }

    _buildMenu() {
        // 1. Encabezado con estado
        const headerItem = new PopupMenu.PopupBaseMenuItem({reactive: false, can_focus: false});
        const headerBox = new St.BoxLayout({
            style_class: 'hotspot-header-box',
            x_expand: true,
            y_align: Clutter.ActorAlign.CENTER,
        });

        const titleCol = createVerticalBox({x_expand: true});
        titleCol.add_child(new St.Label({
            text: 'Zona con cobertura (Hotspot)',
            style_class: 'hotspot-header-title',
        }));
        this._subtitleLabel = new St.Label({
            text: 'Comparte tu conexión mediante Wi-Fi',
            style_class: 'hotspot-header-subtitle',
        });
        titleCol.add_child(this._subtitleLabel);

        this._badge = new St.Label({
            text: 'OFF',
            style_class: 'hotspot-status-badge inactive',
            y_align: Clutter.ActorAlign.CENTER,
        });

        headerBox.add_child(titleCol);
        headerBox.add_child(this._badge);
        headerItem.add_child(headerBox);
        this.menu.addMenuItem(headerItem);

        // 2. Interruptor principal
        this._switchItem = new PopupMenu.PopupSwitchMenuItem('Activar zona Wi-Fi', false);
        this._switchItem.connect('toggled', (_item, state) => {
            if (this._isBusy || this._updatingSwitch)
                return;
            this._toggleHotspot(state);
        });
        this.menu.addMenuItem(this._switchItem);

        // 3. Tarjeta de información de la red
        const infoItem = new PopupMenu.PopupBaseMenuItem({reactive: false, can_focus: false});
        const infoBox = createVerticalBox({
            x_expand: true,
            style_class: 'hotspot-info-card',
        });

        // Fila SSID
        const ssidRow = new St.BoxLayout({style_class: 'hotspot-info-row', x_expand: true});
        ssidRow.add_child(new St.Label({
            text: 'Nombre de red (SSID)',
            style_class: 'hotspot-info-label',
            x_expand: true,
            y_align: Clutter.ActorAlign.CENTER,
        }));
        this._ssidLabel = new St.Label({
            text: '—',
            style_class: 'hotspot-info-value',
            y_align: Clutter.ActorAlign.CENTER,
        });
        ssidRow.add_child(this._ssidLabel);
        infoBox.add_child(ssidRow);

        // Fila Contraseña
        const passRow = new St.BoxLayout({style_class: 'hotspot-info-row', x_expand: true});
        passRow.add_child(new St.Label({
            text: 'Contraseña',
            style_class: 'hotspot-info-label',
            x_expand: true,
            y_align: Clutter.ActorAlign.CENTER,
        }));
        this._passLabel = new St.Label({
            text: '—',
            style_class: 'hotspot-info-value hotspot-pass-value',
            y_align: Clutter.ActorAlign.CENTER,
        });
        passRow.add_child(this._passLabel);
        infoBox.add_child(passRow);

        // Fila Interfaz
        this._ifaceRow = new St.BoxLayout({style_class: 'hotspot-info-row', x_expand: true, visible: false});
        this._ifaceRow.add_child(new St.Label({
            text: 'Interfaz activa',
            style_class: 'hotspot-info-label',
            x_expand: true,
            y_align: Clutter.ActorAlign.CENTER,
        }));
        this._ifaceLabel = new St.Label({
            text: '—',
            style_class: 'hotspot-info-value',
            y_align: Clutter.ActorAlign.CENTER,
        });
        this._ifaceRow.add_child(this._ifaceLabel);
        infoBox.add_child(this._ifaceRow);

        // Fila Dispositivos conectados
        this._clientsRow = new St.BoxLayout({style_class: 'hotspot-info-row', x_expand: true, visible: false});
        this._clientsRow.add_child(new St.Label({
            text: 'Dispositivos conectados',
            style_class: 'hotspot-info-label',
            x_expand: true,
            y_align: Clutter.ActorAlign.CENTER,
        }));
        this._clientsLabel = new St.Label({
            text: '0',
            style_class: 'hotspot-info-value hotspot-clients-pill',
            y_align: Clutter.ActorAlign.CENTER,
        });
        this._clientsRow.add_child(this._clientsLabel);
        infoBox.add_child(this._clientsRow);

        infoItem.add_child(infoBox);
        this.menu.addMenuItem(infoItem);

        this.menu.addMenuItem(new PopupMenu.PopupSeparatorMenuItem());

        // 4. Acciones de contraseña
        this._togglePassItem = new PopupMenu.PopupImageMenuItem('Mostrar contraseña', 'view-reveal-symbolic');
        this._togglePassItem.connect('activate', () => {
            this._showPassword = !this._showPassword;
            this._updatePasswordLabel();
        });
        this.menu.addMenuItem(this._togglePassItem);

        this._copyPassItem = new PopupMenu.PopupImageMenuItem('Copiar contraseña', 'edit-copy-symbolic');
        this._copyPassItem.connect('activate', () => {
            if (this._password) {
                St.Clipboard.get_default().set_text(St.ClipboardType.CLIPBOARD, this._password);
                Main.notify('Zona Wi-Fi (Hotspot)', `Contraseña de «${this._ssid}» copiada al portapapeles`);
            }
        });
        this.menu.addMenuItem(this._copyPassItem);

        // 5. Acción: Abrir Ajustes de Wi-Fi
        const settingsItem = new PopupMenu.PopupImageMenuItem('Ajustes de Wi-Fi…', 'preferences-system-network-symbolic');
        settingsItem.connect('activate', () => {
            this.menu.close();
            try {
                const app = Gio.AppInfo.create_from_commandline(
                    'gnome-control-center wifi',
                    'Wi-Fi Settings',
                    Gio.AppInfoCreateFlags.NONE
                );
                app.launch([], null);
            } catch (e) {
                console.error(`[HotspotIndicator] No se pudo abrir ajustes: ${e.message}`);
            }
        });
        this.menu.addMenuItem(settingsItem);
    }

    _updatePasswordLabel() {
        if (this._destroyed)
            return;
        if (!this._password) {
            this._passLabel.text = '(Sin contraseña / Abierta)';
            this._copyPassItem.visible = false;
            this._togglePassItem.visible = false;
            return;
        }
        this._copyPassItem.visible = true;
        this._togglePassItem.visible = true;
        if (this._showPassword) {
            this._passLabel.text = this._password;
            this._togglePassItem.label.text = 'Ocultar contraseña';
            this._togglePassItem.setIcon('view-conceal-symbolic');
        } else {
            this._passLabel.text = '••••••••';
            this._togglePassItem.label.text = 'Mostrar contraseña';
            this._togglePassItem.setIcon('view-reveal-symbolic');
        }
    }

    _findHotspotConnection() {
        if (!this._nmClient)
            return null;
        const connections = this._nmClient.get_connections() || [];
        for (const conn of connections) {
            const sWifi = conn.get_setting_wireless();
            if (sWifi && (sWifi.get_mode() === 'ap' || sWifi.get_mode() === 'adhoc'))
                return conn;
            if (conn.get_id() === 'Hotspot')
                return conn;
        }
        return null;
    }

    _findActiveHotspotConnection() {
        if (!this._nmClient)
            return null;
        const activeConns = this._nmClient.get_active_connections() || [];
        for (const ac of activeConns) {
            const conn = ac.get_connection();
            const sWifi = conn ? conn.get_setting_wireless() : null;
            if (sWifi && (sWifi.get_mode() === 'ap' || sWifi.get_mode() === 'adhoc'))
                return ac;
            if (ac.get_id() === 'Hotspot')
                return ac;
        }
        return null;
    }

    _syncState() {
        if (this._destroyed)
            return;
        const hotspotConn = this._findHotspotConnection();
        const activeHotspot = this._findActiveHotspotConnection();

        this._hotspotConn = hotspotConn;
        this._isActive = Boolean(activeHotspot);

        // Detectar interfaz de red activa del hotspot
        this._activeIface = null;
        if (activeHotspot) {
            const devs = activeHotspot.get_devices?.() || [];
            if (devs.length > 0 && devs[0].get_iface)
                this._activeIface = devs[0].get_iface();
        }

        // Actualizar SSID
        if (hotspotConn) {
            const sWifi = hotspotConn.get_setting_wireless();
            const ssidBytes = sWifi ? sWifi.get_ssid() : null;
            if (ssidBytes) {
                try {
                    this._ssid = NM.utils_ssid_to_utf8(ssidBytes.get_data()) || hotspotConn.get_id() || 'Hotspot';
                } catch {
                    this._ssid = hotspotConn.get_id() || 'Hotspot';
                }
            } else {
                this._ssid = hotspotConn.get_id() || 'Hotspot';
            }
        }
        this._connectionName = this._ssid;
        this._ssidLabel.text = this._ssid;

        // Actualizar interfaz visual
        this._updatingSwitch = true;
        if (this._isActive) {
            this._icon.remove_style_class_name('hotspot-icon-inactive');
            this._icon.add_style_class_name('hotspot-icon-active');
            this._badge.text = 'ACTIVO';
            this._badge.remove_style_class_name('inactive');
            this._badge.add_style_class_name('active');
            this._subtitleLabel.text = `Transmitiendo red «${this._ssid}»`;
            this._switchItem.setToggleState(true);
            this._clientsRow.visible = true;
            if (this._activeIface) {
                this._ifaceLabel.text = this._activeIface;
                this._ifaceRow.visible = true;
            } else {
                this._ifaceRow.visible = false;
            }
            this._panelCountLabel.visible = this._connectedCount > 0;
            this._panelCountLabel.text = this._connectedCount > 0 ? String(this._connectedCount) : '';
        } else {
            this._icon.remove_style_class_name('hotspot-icon-active');
            this._icon.add_style_class_name('hotspot-icon-inactive');
            this._badge.text = 'INACTIVO';
            this._badge.remove_style_class_name('active');
            this._badge.add_style_class_name('inactive');
            this._subtitleLabel.text = 'Comparte tu conexión mediante Wi-Fi';
            this._switchItem.setToggleState(false);
            this._clientsRow.visible = false;
            this._ifaceRow.visible = false;
            this._connectedCount = 0;
            this._panelCountLabel.visible = false;
            this._panelCountLabel.text = '';
        }
        this._updatingSwitch = false;
    }

    _fetchPassword() {
        const connName = this._hotspotConn ? this._hotspotConn.get_id() : 'Hotspot';
        runSubprocess(
            ['nmcli', '-s', '-g', '802-11-wireless-security.psk', 'connection', 'show', connName],
            this._cancellable,
            stdout => {
                this._password = stdout || '';
                this._updatePasswordLabel();
            }
        );
    }

    _fetchConnectedClients() {
        if (!this._isActive) {
            this._connectedCount = 0;
            this._clientsLabel.text = '0';
            this._panelCountLabel.visible = false;
            return;
        }

        const updateCount = count => {
            if (this._destroyed)
                return;
            this._connectedCount = count;
            this._clientsLabel.text = String(count);
            this._panelCountLabel.visible = this._isActive && count > 0;
            this._panelCountLabel.text = count > 0 ? String(count) : '';
        };

        if (this._activeIface) {
            // Intentar primero con `iw dev <iface> station dump` para contar clientes Wi-Fi reales asociados al AP
            runSubprocess(['iw', 'dev', this._activeIface, 'station', 'dump'], this._cancellable, (stdout, err) => {
                if (!err && stdout !== null) {
                    const stations = stdout.split('\n').filter(l => l.trim().startsWith('Station '));
                    updateCount(stations.length);
                    return;
                }
                // Fallback a `ip neigh show dev <iface>` filtrado a la interfaz del hotspot
                runSubprocess(['ip', 'neigh', 'show', 'dev', this._activeIface], this._cancellable, neighOut => {
                    if (!neighOut) {
                        updateCount(0);
                        return;
                    }
                    const lines = neighOut.split('\n').filter(
                        l => l.includes('lladdr') && (l.includes('REACHABLE') || l.includes('DELAY') || l.includes('PROBE') || l.includes('STALE'))
                    );
                    updateCount(lines.length);
                });
            });
        } else {
            updateCount(0);
        }
    }

    _toggleHotspot(enable) {
        this._isBusy = true;
        const connName = this._hotspotConn ? this._hotspotConn.get_id() : 'Hotspot';

        if (enable) {
            this._subtitleLabel.text = 'Activando zona Wi-Fi…';
            runSubprocess(['nmcli', 'connection', 'up', connName], this._cancellable, (_out, err) => {
                if (err && !this._findActiveHotspotConnection()) {
                    // Fallback: crear/levantar hotspot directo en el dispositivo Wi-Fi
                    runSubprocess(['nmcli', 'device', 'wifi', 'hotspot'], this._cancellable, (_out2, err2) => {
                        this._isBusy = false;
                        this._syncState();
                        this._fetchPassword();
                        this._fetchConnectedClients();
                        if (err2 && !this._isActive)
                            Main.notifyError('Zona Wi-Fi (Hotspot)', `No se pudo activar el Hotspot: ${err2}`);
                    });
                } else {
                    this._isBusy = false;
                    this._syncState();
                    this._fetchPassword();
                    this._fetchConnectedClients();
                }
            });
        } else {
            this._subtitleLabel.text = 'Desactivando zona Wi-Fi…';
            runSubprocess(['nmcli', 'connection', 'down', connName], this._cancellable, () => {
                this._isBusy = false;
                this._syncState();
            });
        }
    }

    destroy() {
        this._destroyed = true;
        if (this._timerId) {
            GLib.Source.remove(this._timerId);
            this._timerId = null;
        }

        if (this._nmClient && this._nmSignals) {
            for (const id of this._nmSignals)
                this._nmClient.disconnect(id);
            this._nmSignals = [];
        }

        this._cancellable?.cancel();
        this._cancellable = null;

        super.destroy();
    }
});

export default class WifiHotspotExtension extends Extension {
    enable() {
        this._indicator = new HotspotIndicator();
        Main.panel.addToStatusArea(this.uuid, this._indicator, 0, 'right');
    }

    disable() {
        this._indicator?.destroy();
        this._indicator = null;
    }
}
