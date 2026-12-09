#!/usr/bin/env python3
"""
Device manager for iOS devices connected via USB.
Handles detection, device info, pairing status, and mounting via ifuse.
"""

import os
import subprocess
import shutil
import json
import time
import logging

logging.basicConfig(level=logging.INFO, format="%(asctime)s [%(levelname)s] %(message)s")
logger = logging.getLogger("ios_device")

DEFAULT_MOUNT_POINT = os.path.expanduser("~/.cache/iphone_mount")

class IOSDeviceManager:
    def __init__(self, mount_point=DEFAULT_MOUNT_POINT):
        self.mount_point = mount_point
        try:
            if not os.path.exists(self.mount_point):
                os.makedirs(self.mount_point, exist_ok=True)
        except OSError:
            try:
                subprocess.run(["fusermount", "-u", "-z", self.mount_point], stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=3)
                time.sleep(0.3)
                os.makedirs(self.mount_point, exist_ok=True)
            except Exception:
                pass

    def check_tools(self):
        """Verify required tools are available on the system."""
        tools = {
            "usbmuxd": shutil.which("usbmuxd") is not None,
            "ideviceinfo": shutil.which("ideviceinfo") is not None,
            "idevice_id": shutil.which("idevice_id") is not None,
            "ifuse": shutil.which("ifuse") is not None,
            "fusermount": shutil.which("fusermount") is not None,
        }
        return tools

    def get_connected_device_udid(self):
        """Returns (udid, connection_type) of connected iOS device, or (None, None)."""
        # 1. First check USB
        try:
            res = subprocess.run(["idevice_id", "-l"], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, timeout=5)
            if res.returncode == 0 and res.stdout.strip():
                lines = [l.strip() for l in res.stdout.splitlines() if l.strip()]
                if lines:
                    return lines[0].split()[0], "usb"
        except Exception as e:
            logger.warning(f"Error checking idevice_id -l: {e}")

        # 2. Check network / Wi-Fi connected devices
        try:
            res = subprocess.run(["idevice_id", "-n"], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, timeout=5)
            if res.returncode == 0 and res.stdout.strip():
                lines = [l.strip() for l in res.stdout.splitlines() if l.strip()]
                if lines:
                    return lines[0].split()[0], "network"
        except Exception as e:
            logger.warning(f"Error checking idevice_id -n: {e}")

        return None, None

    def get_device_info(self):
        """
        Gets device status and metadata.
        Returns a dict:
        {
            "connected": bool,
            "udid": str or None,
            "connection_type": "usb" or "network" or None,
            "name": str or None,
            "model": str or None,
            "ios_version": str or None,
            "locked": bool,
            "paired": bool,
            "mounted": bool,
            "mount_point": str,
            "error_message": str or None
        }
        """
        status = {
            "connected": False,
            "udid": None,
            "connection_type": None,
            "name": None,
            "model": None,
            "ios_version": None,
            "locked": False,
            "paired": True,
            "mounted": self.is_mounted(),
            "mount_point": self.mount_point,
            "error_message": None
        }

        udid, conn_type = self.get_connected_device_udid()
        if not udid:
            # Check with ideviceinfo directly
            try:
                res = subprocess.run(["ideviceinfo", "-k", "UniqueDeviceID"], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, timeout=5)
                if res.returncode == 0 and res.stdout.strip():
                    udid = res.stdout.strip()
                    conn_type = "usb"
            except Exception:
                pass

        if not udid:
            # Try network ideviceinfo
            try:
                res = subprocess.run(["ideviceinfo", "-n", "-k", "UniqueDeviceID"], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, timeout=5)
                if res.returncode == 0 and res.stdout.strip():
                    udid = res.stdout.strip()
                    conn_type = "network"
            except Exception:
                pass

        if not udid:
            status["error_message"] = "No se detectó ningún iPhone conectado por USB o Wi-Fi."
            return status

        status["connected"] = True
        status["udid"] = udid
        status["connection_type"] = conn_type

        # Query basic device info
        try:
            cmd = ["ideviceinfo", "-s"]
            if conn_type == "network":
                cmd = ["ideviceinfo", "-n", "-s"]
            if udid:
                cmd.extend(["-u", udid])

            res = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, timeout=8)
            out = res.stdout
            err = res.stderr

            if "PasswordProtected: true" in out or "PasswordProtected: 1" in out:
                status["locked"] = True

            if "PairingState: Unpaired" in out or "Could not connect to lockdownd" in err or "ERROR" in err:
                if "Could not connect to lockdownd" in err or "Pairing" in err:
                    status["paired"] = False
                    status["error_message"] = "Dispositivo no emparejado. Desbloquea tu iPhone y acepta 'Confiar en este ordenador'."

            for line in out.splitlines():
                if line.startswith("DeviceName:"):
                    status["name"] = line.split(":", 1)[1].strip()
                elif line.startswith("ProductType:"):
                    status["model"] = line.split(":", 1)[1].strip()
                elif line.startswith("ProductVersion:"):
                    status["ios_version"] = line.split(":", 1)[1].strip()

        except Exception as e:
            logger.warning(f"Error querying ideviceinfo: {e}")
            status["error_message"] = str(e)

        if not status["name"]:
            status["name"] = "iPhone"

        return status

    def is_mounted(self):
        """Check if mount_point is currently mounted with fuse."""
        try:
            res = subprocess.run(["mount"], stdout=subprocess.PIPE, text=True)
            for line in res.stdout.splitlines():
                if self.mount_point in line:
                    # Also verify that it's readable
                    if os.path.exists(os.path.join(self.mount_point, "PhotoData")):
                        return True
        except Exception:
            pass
        return False

    def mount(self):
        """Mounts the device media directory to self.mount_point."""
        if self.is_mounted():
            logger.info("Already mounted.")
            return True, "Dispositivo ya montado."

        # First clean up any stale mount
        self.unmount(force=True)

        info = self.get_device_info()
        if not info["connected"]:
            return False, "Conecta tu iPhone por cable USB o asegúrate de que esté conectado a la misma red Wi-Fi."

        if not info["paired"]:
            return False, "Por favor desbloquea el iPhone y selecciona 'Confiar en este ordenador'."

        cmd = ["ifuse", self.mount_point]
        if info["udid"]:
            cmd.extend(["-u", info["udid"]])

        try:
            logger.info(f"Running {' '.join(cmd)}")
            res = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, timeout=15)
            if res.returncode != 0:
                err_msg = res.stderr.strip() or res.stdout.strip() or "Error desconocido al montar con ifuse."
                if "locked" in err_msg.lower() or "password" in err_msg.lower():
                    return False, "El iPhone está bloqueado. Desbloquea la pantalla e inténtalo de nuevo."
                return False, f"Error al montar iPhone: {err_msg}"

            # Wait a moment for FUSE to be ready
            time.sleep(1)

            # Check if mount has PhotoData or DCIM
            photodata_path = os.path.join(self.mount_point, "PhotoData")
            dcim_path = os.path.join(self.mount_point, "DCIM")
            if os.path.exists(photodata_path) or os.path.exists(dcim_path):
                logger.info("Mounted successfully.")
                return True, "iPhone conectado y montado correctamente."
            else:
                return False, "Se montó la unidad, pero no se encontró la carpeta de fotos. Verifica que el iPhone esté desbloqueado."

        except subprocess.TimeoutExpired:
            return False, "Tiempo de espera agotado al intentar conectar con el iPhone. Revisa el cable USB."
        except Exception as e:
            return False, f"Excepción al montar: {e}"

    def unmount(self, force=False):
        """Unmounts self.mount_point safely."""
        try:
            subprocess.run(["fusermount", "-u", self.mount_point], stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=5)
            time.sleep(0.5)
            return True
        except Exception as e:
            logger.warning(f"Unmount error: {e}")
            if force:
                try:
                    subprocess.run(["fusermount", "-u", "-z", self.mount_point], stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=5)
                except Exception:
                    pass
        return False
