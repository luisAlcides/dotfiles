"""Utilidades compartidas para hablar con el rclone mount de OneDrive.

La pausa se implementa deteniendo el montaje. Es la unica forma fiable en
rclone 1.60: limitar el ancho de banda estrangula tambien la propia API de
control (y ya no se puede reanudar), y poner Transfers=0 bloquea las
escrituras en el punto de montaje.

Al detener el servicio, los archivos que aun no se habian subido quedan
intactos en la cache VFS (~/.cache/rclone/vfs) junto con sus metadatos, y
rclone retoma la subida solo al volver a montar.
"""

import base64
import json
import os
import subprocess
import urllib.error
import urllib.request

HOME = os.path.expanduser("~")
RC_URL = "http://127.0.0.1:5572"
RC_ENV = os.path.join(HOME, ".config/rclone/rc.env")
PAUSE_FLAG = os.path.join(HOME, ".cache/rclone/onedrive-paused")
SERVICE = "rclone-onedrive.service"


class RcError(Exception):
    pass


def _credentials():
    user = password = ""
    try:
        with open(RC_ENV) as fh:
            for line in fh:
                key, _, value = line.strip().partition("=")
                if key == "RCLONE_RC_USER":
                    user = value
                elif key == "RCLONE_RC_PASS":
                    password = value
    except OSError:
        pass
    return user, password


def rc(command, params=None, timeout=6):
    """Llama a la API local de rclone y devuelve la respuesta decodificada."""
    payload = json.dumps(params or {}).encode()
    request = urllib.request.Request(
        f"{RC_URL}/{command}", data=payload,
        headers={"Content-Type": "application/json"},
    )
    user, password = _credentials()
    if user:
        token = base64.b64encode(f"{user}:{password}".encode()).decode()
        request.add_header("Authorization", "Basic " + token)
    try:
        with urllib.request.urlopen(request, timeout=timeout) as response:
            return json.load(response)
    except (urllib.error.URLError, OSError, ValueError) as err:
        raise RcError(str(err)) from err


def service_active():
    return subprocess.run(
        ["systemctl", "--user", "is-active", "--quiet", SERVICE]
    ).returncode == 0


def is_paused():
    """Pausado = el usuario lo detuvo a proposito (no un fallo del montaje)."""
    return os.path.exists(PAUSE_FLAG)


def pending_uploads():
    """Cuantos archivos quedan por subir segun la cache en disco."""
    try:
        cache = rc("vfs/stats")["diskCache"]
        return cache["uploadsInProgress"] + cache["uploadsQueued"]
    except (RcError, KeyError):
        return 0


def pause():
    """Detiene el montaje. Lo pendiente queda en cache y se sube al reanudar."""
    os.makedirs(os.path.dirname(PAUSE_FLAG), exist_ok=True)
    with open(PAUSE_FLAG, "w") as fh:
        fh.write("paused\n")
    subprocess.run(["systemctl", "--user", "stop", SERVICE], timeout=120)


def resume():
    """Vuelve a montar y retoma las subidas pendientes."""
    try:
        os.remove(PAUSE_FLAG)
    except FileNotFoundError:
        pass
    subprocess.run(["systemctl", "--user", "start", SERVICE], timeout=120)
