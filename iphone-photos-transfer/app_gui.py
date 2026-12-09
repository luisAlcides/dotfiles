#!/usr/bin/env python3
"""
Native desktop window for iPhone Photos Transfer using GTK 3 and WebKit2GTK.
"""

import sys
import logging
import gi

logger = logging.getLogger("gui")

def run_native_window(url, on_close_callback=None):
    try:
        gi.require_version('Gtk', '3.0')
        gi.require_version('WebKit2', '4.1')
    except ValueError:
        try:
            gi.require_version('WebKit2', '4.0')
        except ValueError:
            logger.warning("WebKit2 4.1 or 4.0 not available")
            return False

    from gi.repository import Gtk, WebKit2, GLib

    class MainWindow(Gtk.Window):
        def __init__(self):
            super().__init__(title="iPhone Fotos - Transferencia a PC")
            self.set_default_size(1180, 780)
            self.set_position(Gtk.WindowPosition.CENTER)

            # WebKit view
            self.webview = WebKit2.WebView()
            settings = self.webview.get_settings()
            settings.set_enable_developer_extras(False)
            settings.set_enable_smooth_scrolling(True)
            settings.set_enable_page_cache(False)

            self.webview.load_uri(url)
            self.add(self.webview)

            self.connect("destroy", self.on_destroy)

        def on_destroy(self, widget):
            if on_close_callback:
                try:
                    on_close_callback()
                except Exception as e:
                    logger.warning(f"Error in on_close callback: {e}")
            Gtk.main_quit()

    win = MainWindow()
    win.show_all()
    Gtk.main()
    return True
