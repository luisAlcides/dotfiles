#!/usr/bin/env python3
"""Indicador de bandeja para el montaje de OneDrive con rclone.

Muestra en la barra superior el estado del montaje, los archivos que se estan
subiendo en este momento y los que fallaron al subir.
"""

import os
import re
import subprocess
import sys

import gi

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import odcommon as od  # noqa: E402

gi.require_version("Gtk", "3.0")
gi.require_version("AyatanaAppIndicator3", "0.1")
gi.require_version("Notify", "0.7")
from gi.repository import AyatanaAppIndicator3 as AppIndicator  # noqa: E402
from gi.repository import GLib, Gtk, Notify  # noqa: E402

HOME = os.path.expanduser("~")
PROJECT_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ICON_DIR = os.path.join(PROJECT_DIR, "icons")
MOUNT_POINT = os.path.join(HOME, "OneDrive")
LOG_FILE = os.path.join(HOME, ".cache/rclone/onedrive-mount.log")
SERVICE = "rclone-onedrive.service"
REFRESH_SECONDS = 5
MAX_MENU_FILES = 8


def human_size(num):
    for unit in ("B", "KB", "MB", "GB", "TB"):
        if abs(num) < 1024 or unit == "TB":
            return f"{num:.0f} {unit}" if unit == "B" else f"{num:.1f} {unit}"
        num /= 1024.0
    return f"{num:.1f} TB"


class OneDriveIndicator:
    def __init__(self):
        self.state = "offline"
        self.paused = False
        self.uploading = []
        self.errored_files = []
        self.errored_count = 0
        self.queued = 0
        self.last_notified_errors = 0

        Notify.init("OneDrive (rclone)")

        self.indicator = AppIndicator.Indicator.new_with_path(
            "rclone-onedrive",
            "onedrive-offline-symbolic",
            AppIndicator.IndicatorCategory.APPLICATION_STATUS,
            ICON_DIR,
        )
        self.indicator.set_status(AppIndicator.IndicatorStatus.ACTIVE)
        self.indicator.set_title("OneDrive (rclone)")

        self.menu = Gtk.Menu()
        self.indicator.set_menu(self.menu)

        self.refresh()
        GLib.timeout_add_seconds(REFRESH_SECONDS, self.refresh)

    # --- consulta de estado -------------------------------------------------

    def service_active(self):
        return subprocess.run(
            ["systemctl", "--user", "is-active", "--quiet", SERVICE]
        ).returncode == 0

    def failed_uploads_from_log(self):
        """Nombres de archivos cuya subida fallo, extraidos del log."""
        try:
            tail = subprocess.run(
                ["tail", "-n", "400", LOG_FILE],
                capture_output=True, text=True, timeout=3,
            ).stdout
        except (OSError, subprocess.SubprocessError):
            return []
        pattern = re.compile(
            r"(?:INFO|ERROR)\s*:\s*(.+?):\s*(?:vfs cache: failed to upload"
            r"|Failed to copy|error uploading)",
            re.IGNORECASE,
        )
        names = []
        for line in tail.splitlines():
            match = pattern.search(line)
            if match:
                name = match.group(1).strip()
                if name and name not in names:
                    names.append(name)
        return names[-MAX_MENU_FILES:]

    def poll(self):
        self.paused = od.is_paused()

        if not self.service_active():
            self.state = "paused" if self.paused else "offline"
            self.uploading, self.errored_files = [], []
            self.errored_count = self.queued = 0
            return

        try:
            vfs = od.rc("vfs/stats")
            core = od.rc("core/stats")
        except od.RcError:
            self.state = "paused" if self.paused else "offline"
            self.uploading, self.errored_files = [], []
            self.errored_count = self.queued = 0
            return

        cache = vfs.get("diskCache", {})
        self.queued = cache.get("uploadsQueued", 0)
        in_progress = cache.get("uploadsInProgress", 0)
        self.errored_count = cache.get("erroredFiles", 0)

        self.uploading = [
            {
                "name": os.path.basename(item.get("name", "?")),
                "path": item.get("name", ""),
                "bytes": item.get("bytes", 0),
                "size": item.get("size", 0),
                "speed": item.get("speed", 0),
            }
            for item in (core.get("transferring") or [])
        ]

        self.errored_files = (
            self.failed_uploads_from_log() if self.errored_count else []
        )

        if self.errored_count:
            self.state = "error"
        elif in_progress or self.queued or self.uploading:
            self.state = "sync"
        else:
            self.state = "idle"

    # --- interfaz -----------------------------------------------------------

    def add_item(self, label, callback=None, sensitive=True):
        item = Gtk.MenuItem(label=label)
        if callback:
            item.connect("activate", callback)
        item.set_sensitive(sensitive and callback is not None)
        self.menu.append(item)
        return item

    def add_separator(self):
        self.menu.append(Gtk.SeparatorMenuItem())

    def build_menu(self):
        for child in self.menu.get_children():
            self.menu.remove(child)

        headers = {
            "offline": "●  Desmontado",
            "idle": "●  Sincronizado",
            "sync": "●  Subiendo archivos…",
            "error": "●  Hay archivos sin subir",
            "paused": "●  Sincronización en pausa",
            "offline": "●  Desmontado",
        }
        self.add_item(headers[self.state], sensitive=False)

        if self.state == "paused":
            self.add_item("    los archivos se subirán al reanudar",
                          sensitive=False)
        elif self.state != "offline":
            self.add_item(f"    {MOUNT_POINT}", sensitive=False)

        if self.uploading:
            self.add_separator()
            self.add_item("Subiendo ahora:", sensitive=False)
            for entry in self.uploading[:MAX_MENU_FILES]:
                if entry["size"] > 0:
                    percent = 100 * entry["bytes"] / entry["size"]
                    detail = (
                        f"{percent:.0f}%  de {human_size(entry['size'])}"
                        f"  ↑{human_size(entry['speed'])}/s"
                    )
                else:
                    detail = human_size(entry["bytes"])
                self.add_item(f"    {entry['name']}  —  {detail}",
                              sensitive=False)
            if len(self.uploading) > MAX_MENU_FILES:
                self.add_item(
                    f"    … y {len(self.uploading) - MAX_MENU_FILES} más",
                    sensitive=False,
                )

        if self.queued:
            self.add_item(f"    {self.queued} en cola de subida",
                          sensitive=False)

        if self.errored_count:
            self.add_separator()
            self.add_item(f"No se subieron ({self.errored_count}):",
                          sensitive=False)
            for name in self.errored_files:
                self.add_item(f"    ⚠ {os.path.basename(name)}",
                              sensitive=False)
            if not self.errored_files:
                self.add_item("    (ver el log para los nombres)",
                              sensitive=False)
            self.add_item("Reintentar subidas pendientes", self.on_retry)

        self.add_separator()
        if self.paused:
            self.add_item("▶  Reanudar sincronización", self.on_resume)
        elif self.state != "offline":
            self.add_item("⏸  Pausar sincronización", self.on_pause)

        self.add_item("Abrir carpeta OneDrive", self.on_open_folder,
                      sensitive=self.state != "offline")
        self.add_item("Ver log", self.on_open_log)
        self.add_separator()

        if self.paused:
            pass
        elif self.state == "offline":
            self.add_item("Montar", self.on_start)
        else:
            self.add_item("Reiniciar montaje", self.on_restart)
            self.add_item("Desmontar", self.on_stop)

        self.add_item("Salir del indicador", Gtk.main_quit)
        self.menu.show_all()

    def update_icon(self):
        self.indicator.set_icon_full(
            f"onedrive-{self.state}-symbolic", "OneDrive"
        )
        if self.state == "paused":
            label = "❚❚"
        elif self.state == "sync":
            pending = len(self.uploading) + self.queued
            label = f"{pending}" if pending else ""
        elif self.state == "error":
            label = f"⚠{self.errored_count}"
        else:
            label = ""
        self.indicator.set_label(label, "88")

    def notify_new_errors(self):
        if self.paused:
            return
        if self.errored_count > self.last_notified_errors:
            note = Notify.Notification.new(
                "OneDrive: archivos sin subir",
                f"{self.errored_count} archivo(s) no se pudieron subir. "
                "Revisa el menú de la nube en la barra superior.",
                "dialog-warning",
            )
            try:
                note.show()
            except GLib.Error:
                pass
        self.last_notified_errors = self.errored_count

    def refresh(self):
        self.poll()
        self.build_menu()
        self.update_icon()
        self.notify_new_errors()
        return True

    # --- acciones -----------------------------------------------------------

    def on_open_folder(self, _widget):
        subprocess.Popen(["xdg-open", MOUNT_POINT])

    def on_open_log(self, _widget):
        subprocess.Popen(["xdg-open", LOG_FILE])

    def on_start(self, _widget):
        subprocess.Popen(["systemctl", "--user", "start", SERVICE])

    def on_stop(self, _widget):
        subprocess.Popen(["systemctl", "--user", "stop", SERVICE])

    def on_restart(self, _widget):
        subprocess.Popen(["systemctl", "--user", "restart", SERVICE])

    def on_pause(self, _widget):
        try:
            od.pause()
        except od.RcError:
            pass
        self.refresh()

    def on_resume(self, _widget):
        try:
            od.resume()
        except od.RcError:
            pass
        self.refresh()

    def on_retry(self, _widget):
        """Fuerza el vaciado de la cola de subida del cache VFS."""
        try:
            od.rc("vfs/forget", timeout=10)
        except od.RcError:
            pass
        subprocess.Popen(["systemctl", "--user", "restart", SERVICE])


if __name__ == "__main__":
    OneDriveIndicator()
    Gtk.main()
