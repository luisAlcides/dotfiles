#!/usr/bin/env python3
"""
Thumbnail and preview generator with disk caching.
Supports JPEG, PNG, HEIC (via exiftool embedded thumb or heif-convert), and Videos (via ffmpegthumbnailer).
Uses thread semaphore to prevent CPU/IO overload.
"""

import os
import subprocess
import threading
import logging
from PIL import Image

logger = logging.getLogger("thumbnails")

DEFAULT_CACHE_DIR = os.path.expanduser("~/.cache/iphone_photos_transfer/thumbs")

class ThumbnailManager:
    def __init__(self, mount_point, cache_dir=DEFAULT_CACHE_DIR):
        self.mount_point = mount_point
        self.cache_dir = cache_dir
        self.grid_thumbs_dir = os.path.join(cache_dir, "grid")
        self.previews_dir = os.path.join(cache_dir, "preview")
        os.makedirs(self.grid_thumbs_dir, exist_ok=True)
        os.makedirs(self.previews_dir, exist_ok=True)
        # Limit concurrent heavy conversions to 3 threads
        self._semaphore = threading.Semaphore(3)

    def get_thumbnail(self, asset, size=240):
        """
        Returns the absolute filepath of the cached thumbnail for the asset,
        or generates it if missing.
        """
        asset_id = str(asset["id"]).replace("::", "_").replace("/", "_")
        cached_file = os.path.join(self.grid_thumbs_dir, f"{asset_id}_{size}.jpg")
        if os.path.exists(cached_file) and os.path.getsize(cached_file) > 0:
            return cached_file

        src_path = os.path.join(self.mount_point, asset["relative_path"])
        if not os.path.exists(src_path):
            return None

        with self._semaphore:
            # Re-check in case another thread generated it while waiting
            if os.path.exists(cached_file) and os.path.getsize(cached_file) > 0:
                return cached_file

            success = self._generate_thumb(src_path, cached_file, max_size=size, is_video=asset.get("is_video", False))
            if success and os.path.exists(cached_file):
                return cached_file
        return None

    def get_preview(self, asset, max_size=1280):
        """
        Returns a high-res preview image filepath for modals.
        """
        asset_id = str(asset["id"]).replace("::", "_").replace("/", "_")
        cached_file = os.path.join(self.previews_dir, f"{asset_id}_{max_size}.jpg")
        if os.path.exists(cached_file) and os.path.getsize(cached_file) > 0:
            return cached_file

        src_path = os.path.join(self.mount_point, asset["relative_path"])
        if not os.path.exists(src_path):
            return None

        with self._semaphore:
            if os.path.exists(cached_file) and os.path.getsize(cached_file) > 0:
                return cached_file

            success = self._generate_thumb(src_path, cached_file, max_size=max_size, is_video=asset.get("is_video", False))
            if success and os.path.exists(cached_file):
                return cached_file
        return None

    def get_file_thumbnail(self, src_path, size=240, is_video=False):
        """
        Returns thumbnail filepath for any arbitrary local file path.
        """
        if not os.path.exists(src_path):
            return None
        import hashlib
        path_hash = hashlib.md5(src_path.encode("utf-8")).hexdigest()
        cached_file = os.path.join(self.grid_thumbs_dir, f"file_{path_hash}_{size}.jpg")
        if os.path.exists(cached_file) and os.path.getsize(cached_file) > 0:
            return cached_file

        with self._semaphore:
            if os.path.exists(cached_file) and os.path.getsize(cached_file) > 0:
                return cached_file
            success = self._generate_thumb(src_path, cached_file, max_size=size, is_video=is_video)
            if success and os.path.exists(cached_file):
                return cached_file
        return None

    def _generate_thumb(self, src_path, dest_path, max_size=240, is_video=False):
        """Generates thumbnail/preview according to file format."""
        try:
            ext = os.path.splitext(src_path)[1].lower()

            if is_video or ext in [".mov", ".mp4", ".m4v"]:
                cmd = [
                    "ffmpegthumbnailer",
                    "-i", src_path,
                    "-o", dest_path,
                    "-s", str(max_size),
                    "-q", "7"
                ]
                res = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=8)
                return res.returncode == 0 and os.path.exists(dest_path)

            elif ext in [".heic", ".heif"]:
                # 1. Try ultra-fast exiftool embedded PreviewImage or ThumbnailImage
                try:
                    for tag in ["-PreviewImage", "-ThumbnailImage"]:
                        res = subprocess.run(
                            ["exiftool", "-b", tag, src_path],
                            stdout=subprocess.PIPE,
                            stderr=subprocess.PIPE,
                            timeout=3
                        )
                        if res.returncode == 0 and len(res.stdout) > 2000:
                            # Save to temp and resize
                            temp_thumb = dest_path + ".tmp.jpg"
                            with open(temp_thumb, "wb") as f:
                                f.write(res.stdout)
                            try:
                                with Image.open(temp_thumb) as img:
                                    img.thumbnail((max_size, max_size), Image.Resampling.LANCZOS)
                                    img.convert("RGB").save(dest_path, "JPEG", quality=82)
                                return True
                            finally:
                                if os.path.exists(temp_thumb):
                                    os.remove(temp_thumb)
                except Exception as e:
                    logger.debug(f"exiftool thumbnail extraction skipped: {e}")

                # 2. Fallback to heif-convert
                temp_jpg = dest_path + ".tmp.jpg"
                cmd = ["heif-convert", "-q", "70", src_path, temp_jpg]
                res = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=20)
                if res.returncode == 0 and os.path.exists(temp_jpg):
                    try:
                        with Image.open(temp_jpg) as img:
                            img.thumbnail((max_size, max_size), Image.Resampling.LANCZOS)
                            img.convert("RGB").save(dest_path, "JPEG", quality=80)
                        return True
                    finally:
                        if os.path.exists(temp_jpg):
                            os.remove(temp_jpg)
                return False

            else:
                # Standard JPEG, PNG, GIF, BMP
                with Image.open(src_path) as img:
                    img.thumbnail((max_size, max_size), Image.Resampling.LANCZOS)
                    img.convert("RGB").save(dest_path, "JPEG", quality=82)
                return True

        except Exception as e:
            logger.error(f"Error generating thumbnail for {src_path}: {e}")
            return False
