#!/usr/bin/env python3
"""Pausa, reanuda o alterna la sincronizacion de OneDrive.

Uso:  odpause.py [pause|resume|toggle|status]
"""

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import odcommon as od  # noqa: E402


def main():
    action = sys.argv[1] if len(sys.argv) > 1 else "toggle"

    if action == "status":
        print("PAUSADA" if od.is_paused() else "activa")
        return 0

    if action == "toggle":
        action = "resume" if od.is_paused() else "pause"

    if action == "pause" and not od.service_active():
        print("OneDrive ya esta desmontado.")
        return 1

    try:
        if action == "pause":
            pending = od.pending_uploads()
            od.pause()
            extra = (f" Quedaron {pending} archivo(s) por subir; se retomaran "
                     "al reanudar.") if pending else ""
            print("Sincronizacion PAUSADA: ~/OneDrive queda desmontado."
                  + extra)
        elif action == "resume":
            od.resume()
            print("Sincronizacion reanudada.")
        else:
            print(__doc__)
            return 2
    except od.RcError as err:
        print(f"No se pudo contactar a rclone: {err}")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
