#!/usr/bin/env python3
"""
Photos database and filesystem reader for iOS.
Reads both the CoreData Photos.sqlite library (albums, metadata, favorites)
AND the physical DCIM storage to ensure 100% of all images on the device are detected.
"""

import os
import shutil
import sqlite3
import datetime
import threading
import logging

logger = logging.getLogger("photos_db")

# Core Data epoch: 2001-01-01 00:00:00 UTC
COREDATA_EPOCH = datetime.datetime(2001, 1, 1, 0, 0, 0, tzinfo=datetime.timezone.utc).timestamp()

class PhotosDatabase:
    def __init__(self, mount_point, cache_dir=None):
        self.mount_point = mount_point
        self.cache_dir = cache_dir or os.path.expanduser("~/.cache/iphone_photos_transfer/db")
        os.makedirs(self.cache_dir, exist_ok=True)
        self.local_db_path = os.path.join(self.cache_dir, "Photos.sqlite")
        self.conn = None
        self.join_table = None
        self.album_col = None
        self.asset_col = None
        self._lock = threading.Lock()
        self._dcim_cache = {}

    def refresh_from_device(self):
        """
        Copies Photos.sqlite and its WAL file from the mounted iPhone to local cache.
        """
        src_sqlite = os.path.join(self.mount_point, "PhotoData", "Photos.sqlite")
        src_wal = os.path.join(self.mount_point, "PhotoData", "Photos.sqlite-wal")

        if not os.path.exists(src_sqlite):
            logger.warning(f"Photos.sqlite not accessible at {src_sqlite}")
            return False, f"No se encontró la base de datos de fotos en {src_sqlite}"

        with self._lock:
            try:
                if self.conn:
                    try:
                        self.conn.close()
                    except Exception:
                        pass
                    self.conn = None

                shutil.copyfile(src_sqlite, self.local_db_path)
                if os.path.exists(src_wal):
                    shutil.copyfile(src_wal, self.local_db_path + "-wal")
                elif os.path.exists(self.local_db_path + "-wal"):
                    try:
                        os.remove(self.local_db_path + "-wal")
                    except Exception:
                        pass

                self.conn = sqlite3.connect(self.local_db_path, check_same_thread=False)
                self._detect_schema_locked()
                return True, "Base de datos sincronizada con éxito."
            except Exception as e:
                logger.error(f"Error copying Photos.sqlite: {e}")
                return False, f"Error al leer base de datos del iPhone: {e}"

    def ensure_connected(self):
        with self._lock:
            if not self.conn:
                if os.path.exists(self.local_db_path):
                    self.conn = sqlite3.connect(self.local_db_path, check_same_thread=False)
                    self._detect_schema_locked()

        if not self.conn:
            success, _ = self.refresh_from_device()
            if not success:
                return False
        return True

    def _detect_schema_locked(self):
        """Detect join table between ZGENERICALBUM and ZASSET dynamically."""
        if not self.conn:
            return

        try:
            cur = self.conn.cursor()
            cur.execute("SELECT name FROM sqlite_master WHERE type='table' AND name LIKE 'Z_%ASSETS'")
            for (name,) in cur.fetchall():
                cur.execute(f"PRAGMA table_info({name})")
                cols = [c[1] for c in cur.fetchall()]
                al_col = next((c for c in cols if "ALBUM" in c and not any(k in c for k in ["KEY", "SUGGESTION", "LIST"])), None)
                as_col = next((c for c in cols if "ASSET" in c and not any(k in c for k in ["KEY", "SUGGESTION", "ALBUM"])), None)
                if al_col and as_col:
                    self.join_table = name
                    self.album_col = al_col
                    self.asset_col = as_col
                    logger.info(f"Detected join table: {name} (album: {al_col}, asset: {as_col})")
                    return
        except Exception as e:
            logger.warning(f"Error detecting schema: {e}")

        self.join_table = "Z_34ASSETS"
        self.album_col = "Z_34ALBUMS"
        self.asset_col = "Z_3ASSETS"

    def get_dcim_photos(self):
        """
        Scans physical DCIM directory on the iPhone mount directly.
        Guarantees that all images present on device storage are found.
        """
        dcim_path = os.path.join(self.mount_point, "DCIM")
        if not os.path.exists(dcim_path):
            return []

        results = []
        try:
            for root, dirs, files in os.walk(dcim_path):
                dirs.sort(reverse=True)
                for f in sorted(files, reverse=True):
                    if f.startswith(".") or f.upper().endswith(".AAE"):
                        continue
                    full_path = os.path.join(root, f)
                    rel_path = os.path.relpath(full_path, self.mount_point)
                    ext = os.path.splitext(f)[1].upper().replace(".", "")
                    is_video = ext in ["MOV", "MP4", "M4V"]

                    mtime_str = ""
                    try:
                        st = os.stat(full_path)
                        mtime_str = datetime.datetime.fromtimestamp(st.st_mtime).strftime("%Y-%m-%d %H:%M:%S")
                    except Exception:
                        pass

                    asset_obj = {
                        "id": f"dcim::{rel_path}",
                        "filename": f,
                        "directory": os.path.dirname(rel_path),
                        "relative_path": rel_path,
                        "width": 0,
                        "height": 0,
                        "date": mtime_str,
                        "uti": "",
                        "is_video": is_video,
                        "duration": 0,
                        "is_favorite": False,
                        "ext": ext
                    }
                    results.append(asset_obj)
                    self._dcim_cache[asset_obj["id"]] = asset_obj
        except Exception as e:
            logger.error(f"Error scanning DCIM: {e}")

        return results

    def get_albums(self):
        """
        Returns all smart and user albums.
        """
        albums = []

        # 1. Physical DCIM Storage (all files)
        dcim_items = self.get_dcim_photos()
        if dcim_items:
            albums.append({
                "id": "dcim_all",
                "title": "Almacenamiento DCIM (Todas)",
                "type": "smart",
                "icon": "hard-drive",
                "count": len(dcim_items),
                "sample_asset_id": dcim_items[0]["id"]
            })

        if not self.ensure_connected():
            return albums

        with self._lock:
            cur = self.conn.cursor()

            # 2. Total active photos in library
            cur.execute("SELECT count(*), MIN(Z_PK) FROM ZASSET WHERE (ZTRASHEDSTATE IS NULL OR ZTRASHEDSTATE = 0)")
            all_row = cur.fetchone()
            all_count = all_row[0] if all_row else 0
            all_sample = all_row[1] if all_row else None

            albums.append({
                "id": "all",
                "title": "Fotos de Biblioteca",
                "type": "smart",
                "icon": "images",
                "count": all_count,
                "sample_asset_id": all_sample
            })

            # 3. Videos
            cur.execute("""
                SELECT count(*), MIN(Z_PK) FROM ZASSET
                WHERE (ZTRASHEDSTATE IS NULL OR ZTRASHEDSTATE = 0)
                  AND (ZKIND = 1 OR ZUNIFORMTYPEIDENTIFIER LIKE '%video%' OR ZUNIFORMTYPEIDENTIFIER LIKE '%movie%')
            """)
            vid_row = cur.fetchone()
            vid_count = vid_row[0] if vid_row else 0
            vid_sample = vid_row[1] if vid_row else None

            if vid_count > 0:
                albums.append({
                    "id": "videos",
                    "title": "Vídeos",
                    "type": "smart",
                    "icon": "video",
                    "count": vid_count,
                    "sample_asset_id": vid_sample
                })

            # 4. Favorites
            cur.execute("""
                SELECT count(*), MIN(Z_PK) FROM ZASSET
                WHERE (ZTRASHEDSTATE IS NULL OR ZTRASHEDSTATE = 0) AND ZFAVORITE = 1
            """)
            fav_row = cur.fetchone()
            fav_count = fav_row[0] if fav_row else 0
            fav_sample = fav_row[1] if fav_row else None

            if fav_count > 0:
                albums.append({
                    "id": "favorites",
                    "title": "Favoritos",
                    "type": "smart",
                    "icon": "heart",
                    "count": fav_count,
                    "sample_asset_id": fav_sample
                })

            # 5. Recently Deleted (Papelera)
            cur.execute("""
                SELECT count(*), MIN(Z_PK) FROM ZASSET
                WHERE ZTRASHEDSTATE = 1
            """)
            trash_row = cur.fetchone()
            trash_count = trash_row[0] if trash_row else 0
            trash_sample = trash_row[1] if trash_row else None

            if trash_count > 0:
                albums.append({
                    "id": "trash",
                    "title": "Papelera (Eliminadas)",
                    "type": "smart",
                    "icon": "trash",
                    "count": trash_count,
                    "sample_asset_id": trash_sample
                })

            # 6. User and app albums (WhatsApp, Instagram, etc.)
            if self.join_table:
                # Include all assets in user albums (both active and recent)
                query = f"""
                    SELECT a.Z_PK, a.ZTITLE, COUNT(ast.Z_PK) as cnt, MIN(ast.Z_PK) as sample_pk
                    FROM ZGENERICALBUM a
                    JOIN {self.join_table} rel ON a.Z_PK = rel.{self.album_col}
                    JOIN ZASSET ast ON rel.{self.asset_col} = ast.Z_PK
                    WHERE (a.ZTRASHEDSTATE IS NULL OR a.ZTRASHEDSTATE = 0)
                      AND a.ZTITLE IS NOT NULL AND a.ZTITLE != ''
                    GROUP BY a.Z_PK
                    HAVING cnt > 0
                    ORDER BY cnt DESC, a.ZTITLE ASC
                """
                cur.execute(query)
                for pk, title, count, sample_pk in cur.fetchall():
                    albums.append({
                        "id": str(pk),
                        "title": title,
                        "type": "user",
                        "icon": "folder",
                        "count": count,
                        "sample_asset_id": sample_pk
                    })

            return albums

    def get_album_photos(self, album_id):
        """
        Returns all photos/videos inside the specified album ID.
        """
        if album_id == "dcim_all":
            return self.get_dcim_photos()

        if not self.ensure_connected():
            return []

        with self._lock:
            cur = self.conn.cursor()
            select_cols = """
                ast.Z_PK, ast.ZDIRECTORY, ast.ZFILENAME, ast.ZWIDTH, ast.ZHEIGHT,
                ast.ZDATECREATED, ast.ZUNIFORMTYPEIDENTIFIER, ast.ZFAVORITE, ast.ZKIND, ast.ZDURATION
            """

            if album_id == "all":
                query = f"""
                    SELECT {select_cols}
                    FROM ZASSET ast
                    WHERE (ast.ZTRASHEDSTATE IS NULL OR ast.ZTRASHEDSTATE = 0)
                    ORDER BY ast.ZDATECREATED DESC
                """
                cur.execute(query)
            elif album_id == "videos":
                query = f"""
                    SELECT {select_cols}
                    FROM ZASSET ast
                    WHERE (ast.ZTRASHEDSTATE IS NULL OR ast.ZTRASHEDSTATE = 0)
                      AND (ast.ZKIND = 1 OR ast.ZUNIFORMTYPEIDENTIFIER LIKE '%video%' OR ast.ZUNIFORMTYPEIDENTIFIER LIKE '%movie%')
                    ORDER BY ast.ZDATECREATED DESC
                """
                cur.execute(query)
            elif album_id == "favorites":
                query = f"""
                    SELECT {select_cols}
                    FROM ZASSET ast
                    WHERE (ast.ZTRASHEDSTATE IS NULL OR ast.ZTRASHEDSTATE = 0) AND ast.ZFAVORITE = 1
                    ORDER BY ast.ZDATECREATED DESC
                """
                cur.execute(query)
            elif album_id == "trash":
                query = f"""
                    SELECT {select_cols}
                    FROM ZASSET ast
                    WHERE ast.ZTRASHEDSTATE = 1
                    ORDER BY ast.ZDATECREATED DESC
                """
                cur.execute(query)
            else:
                # User album by primary key (include all assets attached to this album)
                query = f"""
                    SELECT {select_cols}
                    FROM ZGENERICALBUM a
                    JOIN {self.join_table} rel ON a.Z_PK = rel.{self.album_col}
                    JOIN ZASSET ast ON rel.{self.asset_col} = ast.Z_PK
                    WHERE a.Z_PK = ?
                    ORDER BY ast.ZDATECREATED DESC
                """
                cur.execute(query, (int(album_id),))

            results = []
            for r in cur.fetchall():
                pk, directory, filename, width, height, dt, uti, fav, kind, dur = r
                if not filename:
                    continue

                date_str = ""
                if dt:
                    try:
                        date_val = datetime.datetime.fromtimestamp(COREDATA_EPOCH + dt, tz=datetime.timezone.utc)
                        date_str = date_val.strftime("%Y-%m-%d %H:%M:%S")
                    except Exception:
                        pass

                uti_str = (uti or "").lower()
                is_video = bool(kind == 1 or "video" in uti_str or "movie" in uti_str or filename.lower().endswith((".mov", ".mp4")))

                rel_dir = directory or "DCIM"
                rel_path = f"{rel_dir}/{filename}"

                results.append({
                    "id": str(pk),
                    "filename": filename,
                    "directory": rel_dir,
                    "relative_path": rel_path,
                    "width": width or 0,
                    "height": height or 0,
                    "date": date_str,
                    "uti": uti or "",
                    "is_video": is_video,
                    "duration": round(dur or 0.0, 1),
                    "is_favorite": bool(fav == 1),
                    "ext": os.path.splitext(filename)[1].upper().replace(".", "")
                })

            return results

    def get_asset_by_id(self, asset_id):
        """Fetch asset metadata for a single asset ID."""
        asset_str = str(asset_id)

        # Check DCIM virtual asset
        if asset_str.startswith("dcim::"):
            if asset_str in self._dcim_cache:
                return self._dcim_cache[asset_str]
            rel_path = asset_str[6:]
            filename = os.path.basename(rel_path)
            ext = os.path.splitext(filename)[1].upper().replace(".", "")
            asset_obj = {
                "id": asset_str,
                "filename": filename,
                "directory": os.path.dirname(rel_path),
                "relative_path": rel_path,
                "width": 0,
                "height": 0,
                "date": "",
                "uti": "",
                "is_video": ext in ["MOV", "MP4", "M4V"],
                "duration": 0,
                "is_favorite": False,
                "ext": ext
            }
            self._dcim_cache[asset_str] = asset_obj
            return asset_obj

        if not self.ensure_connected():
            return None

        with self._lock:
            cur = self.conn.cursor()
            if asset_str.isdigit():
                query = """
                    SELECT Z_PK, ZDIRECTORY, ZFILENAME, ZWIDTH, ZHEIGHT,
                           ZDATECREATED, ZUNIFORMTYPEIDENTIFIER, ZFAVORITE, ZKIND, ZDURATION
                    FROM ZASSET
                    WHERE Z_PK = ?
                """
                cur.execute(query, (int(asset_id),))
            else:
                clean_name = os.path.basename(asset_str)
                query = """
                    SELECT Z_PK, ZDIRECTORY, ZFILENAME, ZWIDTH, ZHEIGHT,
                           ZDATECREATED, ZUNIFORMTYPEIDENTIFIER, ZFAVORITE, ZKIND, ZDURATION
                    FROM ZASSET
                    WHERE ZFILENAME = ?
                """
                cur.execute(query, (clean_name,))

            row = cur.fetchone()
            if not row:
                # Fallback: check DCIM directly
                clean_name = os.path.basename(asset_str)
                dcim_candidate = os.path.join(self.mount_point, "DCIM")
                if os.path.exists(dcim_candidate):
                    for root, dirs, files in os.walk(dcim_candidate):
                        if clean_name in files:
                            full_p = os.path.join(root, clean_name)
                            rel_p = os.path.relpath(full_p, self.mount_point)
                            ext = os.path.splitext(clean_name)[1].upper().replace(".", "")
                            return {
                                "id": f"dcim::{rel_p}",
                                "filename": clean_name,
                                "directory": os.path.dirname(rel_p),
                                "relative_path": rel_p,
                                "width": 0,
                                "height": 0,
                                "date": "",
                                "uti": "",
                                "is_video": ext in ["MOV", "MP4", "M4V"],
                                "duration": 0,
                                "is_favorite": False,
                                "ext": ext
                            }
                return None

            pk, directory, filename, width, height, dt, uti, fav, kind, dur = row
            date_str = ""
            if dt:
                try:
                    date_val = datetime.datetime.fromtimestamp(COREDATA_EPOCH + dt, tz=datetime.timezone.utc)
                    date_str = date_val.strftime("%Y-%m-%d %H:%M:%S")
                except Exception:
                    pass

            uti_str = (uti or "").lower()
            is_video = bool(kind == 1 or "video" in uti_str or "movie" in uti_str or filename.lower().endswith((".mov", ".mp4")))
            rel_dir = directory or "DCIM"

            return {
                "id": str(pk),
                "filename": filename,
                "directory": rel_dir,
                "relative_path": f"{rel_dir}/{filename}",
                "width": width or 0,
                "height": height or 0,
                "date": date_str,
                "uti": uti or "",
                "is_video": is_video,
                "duration": round(dur or 0.0, 1),
                "is_favorite": bool(fav == 1),
                "ext": os.path.splitext(filename)[1].upper().replace(".", "")
            }
