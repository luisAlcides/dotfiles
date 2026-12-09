#!/usr/bin/env python3
"""
Transfer Manager to copy and optionally convert photos/videos from iPhone to local PC.
Runs transfers asynchronously with real-time progress, speed calculation, and cancellation support.
"""

import os
import shutil
import subprocess
import threading
import time
import logging

logger = logging.getLogger("transfer")

class TransferManager:
    def __init__(self, mount_point):
        self.mount_point = mount_point
        self.status = {
            "state": "idle", # 'idle', 'running', 'completed', 'cancelled', 'error'
            "total_files": 0,
            "transferred_files": 0,
            "failed_files": [],
            "current_file": "",
            "progress_pct": 0,
            "speed_mbps": 0.0,
            "dest_dir": "",
            "error_message": None,
            "transferred_bytes": 0,
            "total_bytes": 0
        }
        self._cancel_flag = threading.Event()
        self._thread = None
        self._lock = threading.Lock()

    def get_status(self):
        with self._lock:
            return dict(self.status)

    def is_running(self):
        with self._lock:
            return self.status["state"] == "running"

    def cancel(self):
        self._cancel_flag.set()
        with self._lock:
            if self.status["state"] == "running":
                self.status["state"] = "cancelled"
                self.status["current_file"] = "Cancelando..."

    def start_transfer(self, assets, dest_dir, album_name=None, convert_heic=True, subfolder_by_album=False):
        """
        Starts the transfer process in a background thread.
        """
        with self._lock:
            if self.status["state"] == "running":
                return False, "Ya hay una transferencia en curso."

            # Setup destination path
            target_dir = os.path.expanduser(dest_dir)
            if subfolder_by_album and album_name:
                # Sanitize album name for filesystem
                safe_name = "".join(c for c in album_name if c.isalnum() or c in (' ', '_', '-')).strip()
                if not safe_name:
                    safe_name = "Album"
                target_dir = os.path.join(target_dir, safe_name)

            os.makedirs(target_dir, exist_ok=True)

            self._cancel_flag.clear()
            self.status = {
                "state": "running",
                "total_files": len(assets),
                "transferred_files": 0,
                "failed_files": [],
                "current_file": "Iniciando...",
                "progress_pct": 0,
                "speed_mbps": 0.0,
                "dest_dir": target_dir,
                "error_message": None,
                "transferred_bytes": 0,
                "total_bytes": 0
            }

        self._thread = threading.Thread(
            target=self._run_transfer,
            args=(assets, target_dir, convert_heic),
            daemon=True
        )
        self._thread.start()
        return True, "Transferencia iniciada."

    def _run_transfer(self, assets, target_dir, convert_heic):
        total_count = len(assets)
        total_bytes_transferred = 0
        start_time = time.time()
        last_speed_time = start_time
        last_speed_bytes = 0

        logger.info(f"Starting transfer of {total_count} assets to {target_dir}")

        for idx, asset in enumerate(assets):
            if self._cancel_flag.is_set():
                logger.info("Transfer cancelled by user.")
                with self._lock:
                    self.status["state"] = "cancelled"
                    self.status["current_file"] = "Transferencia cancelada."
                return

            filename = asset["filename"]
            rel_path = asset["relative_path"]
            src_file = os.path.join(self.mount_point, rel_path)

            with self._lock:
                self.status["current_file"] = filename
                self.status["transferred_files"] = idx
                self.status["progress_pct"] = round((idx / total_count) * 100, 1)

            if not os.path.exists(src_file):
                logger.warning(f"File not found on device: {src_file}")
                with self._lock:
                    self.status["failed_files"].append({
                        "file": filename,
                        "error": "Archivo no encontrado en el dispositivo."
                    })
                continue

            try:
                dest_file = os.path.join(target_dir, filename)
                file_size = os.path.getsize(src_file)

                ext = os.path.splitext(filename)[1].lower()

                # HEIC conversion if requested
                if convert_heic and ext in [".heic", ".heif"]:
                    base_name = os.path.splitext(filename)[0]
                    dest_jpg = os.path.join(target_dir, f"{base_name}.jpg")
                    
                    # Run heif-convert
                    cmd = ["heif-convert", "-q", "92", src_file, dest_jpg]
                    res = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=30)
                    if res.returncode == 0 and os.path.exists(dest_jpg):
                        # Also copy original timestamp if possible
                        try:
                            shutil.copystat(src_file, dest_jpg)
                        except Exception:
                            pass
                    else:
                        # Fallback: copy original HEIC file
                        logger.warning(f"heif-convert failed for {filename}, copying original.")
                        shutil.copy2(src_file, dest_file)
                else:
                    # Regular copy
                    shutil.copy2(src_file, dest_file)

                # Check for Live Photo companion movie (e.g. IMG_1234.MOV alongside IMG_1234.HEIC)
                src_dir = os.path.dirname(src_file)
                name_without_ext = os.path.splitext(filename)[0]
                companion_mov = os.path.join(src_dir, f"{name_without_ext}.MOV")
                if ext in [".heic", ".jpg", ".jpeg"] and os.path.exists(companion_mov):
                    dest_mov = os.path.join(target_dir, f"{name_without_ext}.MOV")
                    if not os.path.exists(dest_mov):
                        try:
                            shutil.copy2(companion_mov, dest_mov)
                        except Exception:
                            pass

                total_bytes_transferred += file_size

                # Calculate speed every 0.5s
                now = time.time()
                elapsed = now - last_speed_time
                if elapsed >= 0.5:
                    bytes_diff = total_bytes_transferred - last_speed_bytes
                    speed_mbps = (bytes_diff / (1024 * 1024)) / elapsed
                    last_speed_time = now
                    last_speed_bytes = total_bytes_transferred
                    with self._lock:
                        self.status["speed_mbps"] = round(speed_mbps, 2)
                        self.status["transferred_bytes"] = total_bytes_transferred

            except Exception as e:
                logger.error(f"Error copying {filename}: {e}")
                with self._lock:
                    self.status["failed_files"].append({
                        "file": filename,
                        "error": str(e)
                    })

        with self._lock:
            self.status["transferred_files"] = total_count
            self.status["progress_pct"] = 100
            self.status["state"] = "completed"
            self.status["current_file"] = "¡Transferencia completada!"
            self.status["speed_mbps"] = 0.0

        logger.info(f"Transfer finished successfully. Transferred {total_count} files.")
