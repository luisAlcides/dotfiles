#!/usr/bin/env python3
"""
Main launcher for iPhone Photos Transfer.
Starts the backend server and opens either a native WebKitGTK window or the default browser.
"""

import os
import sys
import time
import threading
import webbrowser
import argparse
import signal
import logging

logging.basicConfig(level=logging.INFO, format="%(asctime)s [%(levelname)s] %(message)s")
logger = logging.getLogger("main")

from server import AppBackend
from app_gui import run_native_window

def main():
    parser = argparse.ArgumentParser(description="iPhone Photos Transfer")
    parser.add_argument("--port", type=int, default=5080, help="Port to run backend on")
    parser.add_argument("--browser", action="store_true", help="Force opening in browser instead of native window")
    args = parser.parse_args()

    backend = AppBackend(port=args.port)

    # Start server in thread
    server_thread = threading.Thread(target=backend.start, daemon=True)
    server_thread.start()

    # Wait for server to bind port
    time.sleep(0.5)
    url = f"http://127.0.0.1:{backend.port}"
    logger.info(f"iPhone Photos Transfer running at {url}")

    # Handle Ctrl+C cleanly
    def signal_handler(sig, frame):
        logger.info("Exiting application...")
        backend.shutdown()
        sys.exit(0)

    signal.signal(signal.SIGINT, signal_handler)
    signal.signal(signal.SIGTERM, signal_handler)

    has_display = bool(os.environ.get("DISPLAY") or os.environ.get("WAYLAND_DISPLAY"))

    if not args.browser and has_display:
        logger.info("Launching native GTK WebKit window...")
        success = run_native_window(url, on_close_callback=backend.shutdown)
        if not success:
            logger.info("Falling back to web browser...")
            webbrowser.open(url)
            server_thread.join()
    else:
        logger.info("Opening default web browser...")
        webbrowser.open(url)
        try:
            while True:
                time.sleep(1)
        except KeyboardInterrupt:
            signal_handler(None, None)

if __name__ == "__main__":
    main()
