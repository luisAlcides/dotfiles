#!/usr/bin/env python3
"""
KDE Connect & GSConnect integration manager for iPhone Photos Transfer.
Detects paired devices, monitors the receive directory, and processes/converts received photos.
"""

import os
import shutil
import subprocess
import logging
import time
from datetime import datetime

logger = logging.getLogger("kdeconnect")

class KDEConnectManager:
    def __init__(self):
        self.supported_exts = {".heic", ".heif", ".jpg", ".jpeg", ".png", ".mov", ".mp4", ".dng"}

    def get_kdeconnect_info(self):
        """
        Queries dconf and DBus to inspect GSConnect / KDE Connect devices and settings.
        """
        info = {
            "has_kdeconnect": False,
            "system_type": None,  # 'gsconnect' or 'kdeconnect'
            "device_name": None,
            "device_id": None,
            "is_connected": False,
            "receive_directory": os.path.expanduser("~/Downloads"),
            "devices": []
        }

        # Check GSConnect first (GNOME)
        try:
            res = subprocess.run(
                ["dconf", "dump", "/org/gnome/shell/extensions/gsconnect/"],
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
                text=True,
                timeout=3
            )
            if res.returncode == 0 and res.stdout:
                info["has_kdeconnect"] = True
                info["system_type"] = "gsconnect"
                content = res.stdout

                # Parse devices from dconf dump
                current_section = None
                devices_map = {}
                for line in content.splitlines():
                    line = line.strip()
                    if line.startswith("[") and line.endswith("]"):
                        current_section = line[1:-1]
                        continue
                    if not current_section:
                        continue

                    if current_section.startswith("device/"):
                        parts = current_section.split("/")
                        dev_id = parts[1]
                        if dev_id not in devices_map:
                            devices_map[dev_id] = {
                                "id": dev_id,
                                "name": "Dispositivo",
                                "receive_dir": None
                            }
                        
                        if len(parts) == 2:
                            # Root device section
                            if line.startswith("name="):
                                raw_name = line.split("=", 1)[1].strip("'\"")
                                devices_map[dev_id]["name"] = raw_name
                        elif len(parts) >= 3 and parts[2] == "plugin":
                            if len(parts) >= 4 and parts[3] == "share":
                                if line.startswith("receive-directory="):
                                    raw_dir = line.split("=", 1)[1].strip("'\"")
                                    devices_map[dev_id]["receive_dir"] = os.path.expanduser(raw_dir)

                # Pick the preferred device (prefer iPhone if found)
                preferred = None
                for d in devices_map.values():
                    if "iphone" in d["name"].lower():
                        preferred = d
                        break
                if not preferred and devices_map:
                    preferred = list(devices_map.values())[0]

                if preferred:
                    info["device_name"] = preferred["name"]
                    info["device_id"] = preferred["id"]
                    if preferred.get("receive_dir"):
                        info["receive_directory"] = preferred["receive_dir"]

                    # Query live connection state via gdbus
                    try:
                        cmd = [
                            "gdbus", "call", "--session",
                            "--dest", "org.gnome.Shell.Extensions.GSConnect",
                            "--object-path", f"/org/gnome/Shell/Extensions/GSConnect/Device/{preferred['id']}",
                            "--method", "org.freedesktop.DBus.Properties.Get",
                            "org.gnome.Shell.Extensions.GSConnect.Device", "Connected"
                        ]
                        dbus_res = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, timeout=2)
                        if dbus_res.returncode == 0:
                            info["is_connected"] = "<true>" in dbus_res.stdout
                    except Exception as e:
                        logger.debug(f"Error querying GSConnect DBus: {e}")

                info["devices"] = list(devices_map.values())
        except Exception as e:
            logger.debug(f"Error reading GSConnect: {e}")

        # If Videos directory contains recent HEIC/iPhone photos and no receive_dir was found, check Videos
        videos_dir = os.path.expanduser("~/Videos")
        if not os.path.exists(info["receive_directory"]):
            if os.path.exists(videos_dir):
                info["receive_directory"] = videos_dir

        return info

    def get_received_photos(self, custom_dir=None):
        """
        Scans the receive directory for photo and video files.
        Returns a sorted list of photo info dictionaries.
        """
        info = self.get_kdeconnect_info()
        scan_dir = os.path.expanduser(custom_dir) if custom_dir else info["receive_directory"]

        if not os.path.exists(scan_dir):
            return {
                "scan_dir": scan_dir,
                "photos": [],
                "error": "El directorio no existe."
            }

        photos = []
        try:
            entries = os.scandir(scan_dir)
            for entry in entries:
                if entry.is_file():
                    ext = os.path.splitext(entry.name)[1].lower()
                    if ext in self.supported_exts:
                        try:
                            stat = entry.stat()
                            mtime = stat.st_mtime
                            date_str = datetime.fromtimestamp(mtime).strftime("%Y-%m-%d %H:%M")
                            is_video = ext in {".mov", ".mp4"}
                            is_heic = ext in {".heic", ".heif"}
                            photos.append({
                                "filename": entry.name,
                                "path": entry.path,
                                "size": stat.st_size,
                                "date": date_str,
                                "mtime": mtime,
                                "is_video": is_video,
                                "is_heic": is_heic,
                                "relative_path": entry.name
                            })
                        except OSError:
                            continue
        except Exception as e:
            logger.error(f"Error scanning receive dir: {e}")
            return {
                "scan_dir": scan_dir,
                "photos": [],
                "error": str(e)
            }

        # Sort by mtime descending (newest first)
        photos.sort(key=lambda x: x["mtime"], reverse=True)

        return {
            "scan_dir": scan_dir,
            "photos": photos,
            "error": None
        }

    def import_files(self, filenames, target_dir, convert_heic=True, delete_after=False, custom_source_dir=None):
        """
        Imports selected files from the KDE Connect directory to target_dir.
        Optionally converts HEIC to JPG and deletes source files.
        """
        info = self.get_kdeconnect_info()
        source_dir = os.path.expanduser(custom_source_dir) if custom_source_dir else info["receive_directory"]
        dest_dir = os.path.expanduser(target_dir)
        os.makedirs(dest_dir, exist_ok=True)

        imported = 0
        failed = []

        for name in filenames:
            src_path = os.path.join(source_dir, name)
            if not os.path.exists(src_path):
                failed.append({"filename": name, "error": "Archivo no encontrado"})
                continue

            ext = os.path.splitext(name)[1].lower()
            dest_path = os.path.join(dest_dir, name)

            try:
                if convert_heic and ext in {".heic", ".heif"}:
                    base_name = os.path.splitext(name)[0]
                    dest_jpg = os.path.join(dest_dir, f"{base_name}.jpg")
                    cmd = ["heif-convert", "-q", "92", src_path, dest_jpg]
                    res = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=30)
                    if res.returncode == 0 and os.path.exists(dest_jpg):
                        try:
                            shutil.copystat(src_path, dest_jpg)
                        except Exception:
                            pass
                        if delete_after:
                            os.remove(src_path)
                        imported += 1
                        continue
                    else:
                        logger.warning(f"heif-convert failed for {name}, falling back to copy.")

                # Fallback / Normal copy
                shutil.copy2(src_path, dest_path)
                if delete_after:
                    os.remove(src_path)
                imported += 1

            except Exception as e:
                logger.error(f"Error importing {name}: {e}")
                failed.append({"filename": name, "error": str(e)})

        return {
            "success": True,
            "imported_count": imported,
            "failed": failed,
            "target_dir": dest_dir
        }
