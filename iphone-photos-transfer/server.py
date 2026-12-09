#!/usr/bin/env python3
"""
HTTP API and static server for iPhone Photos Transfer.
Provides clean REST API endpoints for device detection, albums, photos, thumbnails,
transfers, Wi-Fi web upload, and KDE Connect integration.
"""

import os
import sys
import io
import json
import socket
import urllib.parse
import subprocess
import logging
from http.server import ThreadingHTTPServer, SimpleHTTPRequestHandler
from email.parser import BytesFeedParser
from email.policy import default

import qrcode

from ios_device import IOSDeviceManager
from photos_db import PhotosDatabase
from thumbnail_manager import ThumbnailManager
from transfer_manager import TransferManager
from kdeconnect_manager import KDEConnectManager

logger = logging.getLogger("server")

def get_local_ip():
    """Returns local LAN IP address for connecting other devices on the same Wi-Fi."""
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        s.connect(('1.1.1.1', 80))
        ip = s.getsockname()[0]
    except Exception:
        ip = "127.0.0.1"
    finally:
        s.close()
    return ip


class AppRequestHandler(SimpleHTTPRequestHandler):
    def __init__(self, *args, **kwargs):
        self.static_dir = os.path.join(os.path.dirname(os.path.abspath(__file__)), "static")
        super().__init__(*args, directory=self.static_dir, **kwargs)

    @property
    def app(self):
        return self.server.app_instance

    def log_message(self, format, *args):
        # Suppress spammy log output for thumbnails
        if "/api/thumbnail/" in args[0] or "/api/kdeconnect/thumbnail/" in args[0]:
            return
    def end_headers(self):
        self.send_header("Access-Control-Allow-Origin", "*")
        if self.path.endswith(".html") or self.path.endswith(".js") or self.path.endswith(".css") or self.path in ("/", "/wifi"):
            self.send_header("Cache-Control", "no-cache, no-store, must-revalidate")
            self.send_header("Pragma", "no-cache")
            self.send_header("Expires", "0")
        super().end_headers()

    def _send_json(self, data, status_code=200):
        body = json.dumps(data).encode("utf-8")
        self.send_response(status_code)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Access-Control-Allow-Origin", "*")
        self.send_header("Cache-Control", "no-cache, no-store, must-revalidate")
        self.end_headers()
        self.wfile.write(body)

    def _send_error_json(self, message, status_code=400):
        self._send_json({"error": True, "message": message}, status_code=status_code)

    def _read_json_body(self):
        content_length = int(self.headers.get("Content-Length", 0))
        if content_length <= 0:
            return {}
        body = self.rfile.read(content_length)
        try:
            return json.loads(body.decode("utf-8"))
        except Exception:
            return {}

    def do_GET(self):
        try:
            parsed = urllib.parse.urlparse(self.path)
            path = parsed.path

            if path == "/wifi":
                self.path = "/wifi.html"
                return super().do_GET()

            elif path == "/api/status":
                info = self.app.device_mgr.get_device_info()
                kde_info = self.app.kde_mgr.get_kdeconnect_info()
                self._send_json({
                    "device": info,
                    "kdeconnect": kde_info,
                    "transfer": self.app.transfer_mgr.get_status()
                })
                return

            elif path == "/api/network-info":
                ip = get_local_ip()
                wifi_url = f"http://{ip}:{self.app.port}/wifi"
                self._send_json({
                    "ip": ip,
                    "port": self.app.port,
                    "wifi_url": wifi_url,
                    "hostname": socket.gethostname(),
                    "kdeconnect": self.app.kde_mgr.get_kdeconnect_info()
                })
                return

            elif path == "/api/qr":
                ip = get_local_ip()
                wifi_url = f"http://{ip}:{self.app.port}/wifi"
                qr = qrcode.QRCode(box_size=8, border=2)
                qr.add_data(wifi_url)
                qr.make(fit=True)
                img = qr.make_image(fill_color="#0f172a", back_color="#ffffff")
                buf = io.BytesIO()
                img.save(buf, format="PNG")
                png_data = buf.getvalue()

                self.send_response(200)
                self.send_header("Content-Type", "image/png")
                self.send_header("Content-Length", str(len(png_data)))
                self.send_header("Cache-Control", "no-cache")
                self.end_headers()
                self.wfile.write(png_data)
                return

            elif path == "/api/kdeconnect/info":
                info = self.app.kde_mgr.get_kdeconnect_info()
                self._send_json(info)
                return

            elif path == "/api/kdeconnect/photos":
                res = self.app.kde_mgr.get_received_photos()
                self._send_json(res)
                return

            elif path.startswith("/api/kdeconnect/thumbnail/"):
                raw_filename = path[len("/api/kdeconnect/thumbnail/"):]
                filename = urllib.parse.unquote(raw_filename)
                info = self.app.kde_mgr.get_kdeconnect_info()
                src_path = os.path.join(info["receive_directory"], filename)

                if not os.path.exists(src_path):
                    self.send_error(404, "File not found")
                    return

                is_video = os.path.splitext(filename)[1].lower() in [".mov", ".mp4"]
                thumb_path = self.app.thumb_mgr.get_file_thumbnail(src_path, size=260, is_video=is_video)
                if not thumb_path or not os.path.exists(thumb_path):
                    self._send_placeholder_image(is_video=is_video)
                    return

                self._serve_image_file(thumb_path)
                return

            elif path == "/api/albums":
                albums = self.app.photos_db.get_albums()
                self._send_json({"albums": albums})
                return

            elif path.startswith("/api/album/") and path.endswith("/photos"):
                parts = path.split("/")
                album_id = parts[3]
                photos = self.app.photos_db.get_album_photos(album_id)
                self._send_json({"album_id": album_id, "photos": photos})
                return

            elif path.startswith("/api/thumbnail/"):
                raw_id = path[len("/api/thumbnail/"):]
                asset_id = urllib.parse.unquote(raw_id)
                asset = self.app.photos_db.get_asset_by_id(asset_id)
                if not asset:
                    self.send_error(404, "Asset not found")
                    return

                thumb_path = self.app.thumb_mgr.get_thumbnail(asset, size=260)
                if not thumb_path or not os.path.exists(thumb_path):
                    self._send_placeholder_image(is_video=asset.get("is_video", False))
                    return

                self._serve_image_file(thumb_path)
                return

            elif path.startswith("/api/photo-preview/"):
                raw_id = path[len("/api/photo-preview/"):]
                asset_id = urllib.parse.unquote(raw_id)
                asset = self.app.photos_db.get_asset_by_id(asset_id)
                if not asset:
                    self.send_error(404, "Asset not found")
                    return

                preview_path = self.app.thumb_mgr.get_preview(asset, max_size=1280)
                if not preview_path or not os.path.exists(preview_path):
                    self._send_placeholder_image(is_video=asset.get("is_video", False))
                    return

                self._serve_image_file(preview_path)
                return

            elif path == "/api/transfer/status":
                status = self.app.transfer_mgr.get_status()
                self._send_json(status)
                return

            # Serve static HTML/JS/CSS
            if path == "/":
                self.path = "/index.html"
            return super().do_GET()
        except Exception as e:
            logger.exception(f"Error handling GET {self.path}: {e}")
            self._send_error_json(str(e), 500)

    def do_POST(self):
        try:
            parsed = urllib.parse.urlparse(self.path)
            path = parsed.path

            if path == "/api/mount":
                success, msg = self.app.device_mgr.mount()
                if success:
                    db_success, db_msg = self.app.photos_db.refresh_from_device()
                    if not db_success:
                        self._send_json({"success": False, "message": f"{msg} Pero: {db_msg}"})
                        return
                self._send_json({"success": success, "message": msg})
                return

            elif path == "/api/unmount":
                self.app.device_mgr.unmount()
                self._send_json({"success": True, "message": "Dispositivo desmontado con seguridad."})
                return

            elif path == "/api/select-folder":
                default_dir = os.path.expanduser("~/Pictures/iPhone_Photos")
                os.makedirs(default_dir, exist_ok=True)
                chosen_dir = default_dir

                try:
                    cmd = [
                        "zenity",
                        "--file-selection",
                        "--directory",
                        f"--filename={default_dir}/",
                        "--title=Selecciona la carpeta de destino para las fotos"
                    ]
                    res = subprocess.run(cmd, stdout=subprocess.PIPE, text=True, timeout=60)
                    if res.returncode == 0 and res.stdout.strip():
                        chosen_dir = res.stdout.strip()
                except Exception as e:
                    logger.warning(f"Error opening zenity: {e}")

                self._send_json({"selected_dir": chosen_dir})
                return

            elif path == "/api/upload":
                # Handles Wi-Fi upload from mobile browser
                content_type = self.headers.get("Content-Type", "")
                content_length = int(self.headers.get("Content-Length", 0))
                if "multipart/form-data" not in content_type:
                    self._send_error_json("Expected multipart/form-data")
                    return

                body = self.rfile.read(content_length)
                parser = BytesFeedParser(policy=default)
                parser.feed(b"Content-Type: " + content_type.encode("latin-1") + b"\r\n\r\n" + body)
                msg = parser.close()

                file_bytes = None
                filename = None
                album_name = ""
                convert_heic = True

                for part in msg.iter_parts():
                    param_name = part.get_param("name", header="content-disposition")
                    if param_name == "album_name":
                        album_name = part.get_payload(decode=True).decode("utf-8", errors="replace").strip()
                    elif param_name == "convert_heic":
                        val = part.get_payload(decode=True).decode("utf-8", errors="replace").strip().lower()
                        convert_heic = val in ("true", "1", "yes")
                    elif param_name == "file":
                        filename = part.get_filename()
                        file_bytes = part.get_payload(decode=True)

                if not filename or not file_bytes:
                    self._send_error_json("No se proporcionó archivo válido.")
                    return

                safe_filename = os.path.basename(filename)
                dest_dir = os.path.expanduser("~/Pictures/iPhone_Photos")
                if album_name:
                    safe_album = "".join(c for c in album_name if c.isalnum() or c in (' ', '_', '-')).strip()
                    if safe_album:
                        dest_dir = os.path.join(dest_dir, safe_album)
                os.makedirs(dest_dir, exist_ok=True)

                target_path = os.path.join(dest_dir, safe_filename)
                with open(target_path, "wb") as f:
                    f.write(file_bytes)

                converted = False
                ext = os.path.splitext(safe_filename)[1].lower()
                if convert_heic and ext in [".heic", ".heif"]:
                    base_name = os.path.splitext(safe_filename)[0]
                    dest_jpg = os.path.join(dest_dir, f"{base_name}.jpg")
                    cmd = ["heif-convert", "-q", "92", target_path, dest_jpg]
                    res = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=30)
                    if res.returncode == 0 and os.path.exists(dest_jpg):
                        converted = True

                self._send_json({"success": True, "filename": safe_filename, "converted": converted})
                return

            elif path == "/api/kdeconnect/import":
                data = self._read_json_body()
                filenames = data.get("filenames", [])
                target_dir = data.get("dest_dir", "~/Pictures/iPhone_Photos")
                convert_heic = data.get("convert_heic", True)
                delete_after = data.get("delete_after", False)

                if not filenames:
                    self._send_error_json("No se seleccionaron archivos para importar.")
                    return

                res = self.app.kde_mgr.import_files(
                    filenames=filenames,
                    target_dir=target_dir,
                    convert_heic=convert_heic,
                    delete_after=delete_after
                )
                self._send_json(res)
                return

            elif path == "/api/transfer/start":
                data = self._read_json_body()
                album_id = data.get("album_id")
                asset_ids = data.get("asset_ids", [])
                raw_dest = data.get("dest_dir") or "~/Pictures/iPhone_Photos"
                dest_dir = os.path.expanduser(raw_dest)
                album_name = data.get("album_name", "")
                convert_heic = data.get("convert_heic", True)
                subfolder_by_album = data.get("subfolder_by_album", False)

                assets_to_transfer = []
                if asset_ids:
                    for aid in asset_ids:
                        ast = self.app.photos_db.get_asset_by_id(aid)
                        if ast:
                            assets_to_transfer.append(ast)
                elif album_id:
                    assets_to_transfer = self.app.photos_db.get_album_photos(album_id)

                if not assets_to_transfer:
                    self._send_error_json("No se seleccionaron fotos o el álbum está vacío.")
                    return

                success, msg = self.app.transfer_mgr.start_transfer(
                    assets=assets_to_transfer,
                    dest_dir=dest_dir,
                    album_name=album_name,
                    convert_heic=convert_heic,
                    subfolder_by_album=subfolder_by_album
                )
                self._send_json({"success": success, "message": msg, "count": len(assets_to_transfer)})
                return

            elif path == "/api/transfer/cancel":
                self.app.transfer_mgr.cancel()
                self._send_json({"success": True, "message": "Cancelando transferencia..."})
                return

            elif path == "/api/open-destination":
                data = self._read_json_body()
                raw_dir = data.get("dir") or "~/Pictures/iPhone_Photos"
                target_dir = os.path.expanduser(raw_dir)
                if os.path.exists(target_dir):
                    subprocess.Popen(["xdg-open", target_dir])
                    self._send_json({"success": True})
                else:
                    self._send_error_json("La carpeta especificada no existe.")
                return

            self._send_error_json("Endpoint no encontrado", 404)
        except Exception as e:
            logger.exception(f"Error handling POST {self.path}: {e}")
            self._send_error_json(str(e), 500)

    def _serve_image_file(self, filepath):
        try:
            with open(filepath, "rb") as f:
                content = f.read()
            self.send_response(200)
            self.send_header("Content-Type", "image/jpeg")
            self.send_header("Content-Length", str(len(content)))
            self.send_header("Cache-Control", "public, max-age=86400")
            self.end_headers()
            self.wfile.write(content)
        except Exception as e:
            self.send_error(500, f"Error reading image: {e}")

    def _send_placeholder_image(self, is_video=False):
        bg = "#1e293b"
        fg = "#64748b"
        icon_path = 'M15 10l4.553-2.276A1 1 0 0121 8.618v6.764a1 1 0 01-1.447.894L15 14M5 18h8a2 2 0 002-2V8a2 2 0 00-2-2H5a2 2 0 00-2 2v8a2 2 0 002 2z' if is_video else 'M4 16l4.586-4.586a2 2 0 012.828 0L16 16m-2-2l1.586-1.586a2 2 0 012.828 0L20 14m-6-6h.01M6 20h12a2 2 0 002-2V6a2 2 0 00-2-2H6a2 2 0 00-2 2v12a2 2 0 002 2z'
        svg = f'''<svg xmlns="http://www.w3.org/2000/svg" width="240" height="240" viewBox="0 0 24 24" fill="none" stroke="{fg}" stroke-width="1.5">
            <rect width="100%" height="100%" fill="{bg}"/>
            <path stroke-linecap="round" stroke-linejoin="round" d="{icon_path}" />
        </svg>'''.encode("utf-8")
        self.send_response(200)
        self.send_header("Content-Type", "image/svg+xml")
        self.send_header("Content-Length", str(len(svg)))
        self.send_header("Cache-Control", "public, max-age=3600")
        self.end_headers()
        self.wfile.write(svg)


class AppBackend:
    def __init__(self, port=5080):
        self.port = port
        self.device_mgr = IOSDeviceManager()
        self.photos_db = PhotosDatabase(self.device_mgr.mount_point)
        self.thumb_mgr = ThumbnailManager(self.device_mgr.mount_point)
        self.transfer_mgr = TransferManager(self.device_mgr.mount_point)
        self.kde_mgr = KDEConnectManager()
        self.server = None

    def start(self):
        # Bind to 0.0.0.0 so local network / iPhone can connect via Wi-Fi
        while True:
            try:
                self.server = ThreadingHTTPServer(("0.0.0.0", self.port), AppRequestHandler)
                self.server.app_instance = self
                local_ip = get_local_ip()
                logger.info(f"Server started on http://127.0.0.1:{self.port} and http://{local_ip}:{self.port}")
                break
            except OSError as e:
                if "Address already in use" in str(e):
                    self.port += 1
                else:
                    raise
        self.server.serve_forever()

    def shutdown(self):
        if self.server:
            self.server.shutdown()
        self.device_mgr.unmount()
