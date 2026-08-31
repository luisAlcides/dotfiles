#!/usr/bin/env python3
"""Resumen en texto del estado de sincronizacion de OneDrive (rclone)."""

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import odcommon as od  # noqa: E402

rc = od.rc


def main():
    if od.is_paused():
        print("OneDrive: sincronización PAUSADA (usa odresume para reanudar).")
        print("  Los archivos pendientes están en la caché local y se subirán")
        print("  automáticamente al reanudar.")
        return 0

    if not od.service_active():
        print("OneDrive: desmontado (usa odup para montarlo).")
        return 1

    try:
        cache = rc("vfs/stats")["diskCache"]
        transferring = rc("core/stats").get("transferring") or []
    except (od.RcError, KeyError) as err:
        print(f"OneDrive: no responde la API de rclone ({err})")
        return 1

    print("OneDrive montado en ~/OneDrive")
    print(f"  subiendo ahora : {cache['uploadsInProgress']}")
    print(f"  en cola        : {cache['uploadsQueued']}")
    print(f"  con error      : {cache['erroredFiles']}")
    print(f"  cache en disco : {cache['bytesUsed'] / 1048576:.1f} MB "
          f"en {cache['files']} archivos")

    if transferring:
        print("  archivos en vuelo:")
        for item in transferring:
            size = item.get("size") or 0
            percent = 100 * item.get("bytes", 0) / size if size else 0
            speed = item.get("speed", 0) / 1048576
            print(f"    {item.get('name', '?')}  {percent:.0f}%  "
                  f"({speed:.1f} MB/s)")

    if cache["erroredFiles"]:
        print("\n  Hay archivos que no se subieron. Revisa:  oderr")
    return 0


if __name__ == "__main__":
    sys.exit(main())
