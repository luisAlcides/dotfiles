// Frontend controller for iPhone Photos Transfer with Wi-Fi & KDE Connect support

let state = {
  viewMode: "device", // 'device' or 'kdeconnect'
  device: {
    connected: false,
    mounted: false,
    name: "iPhone",
    locked: false,
    paired: true,
    connectionType: "usb"
  },
  currentAlbumId: "dcim_all",
  currentAlbumTitle: "Todas las fotos (DCIM)",
  albums: [],
  photos: [],
  selectedAssetIds: new Set(),
  
  // KDE Connect state
  kdeInfo: {
    hasKde: false,
    deviceName: "Alcides’s iPhone",
    receiveDir: "/home/heracle/Videos",
    isConnected: false
  },
  kdePhotos: [],
  selectedKdeFilenames: new Set(),

  destFolder: "/home/heracle/Pictures/iPhone_Photos",
  isTransferring: false,
  transferPollInterval: null,
  activePreviewAsset: null
};

// DOM Elements
const el = {
  // Header Tabs
  tabBtnUsb: document.getElementById("tab-btn-usb"),
  tabBtnKde: document.getElementById("tab-btn-kde"),
  tabBtnWifi: document.getElementById("tab-btn-wifi"),
  tabBadgeKde: document.getElementById("tab-badge-kde"),

  devicePill: document.getElementById("device-pill"),
  deviceLabel: document.getElementById("device-label"),
  btnReconnect: document.getElementById("btn-reconnect"),
  destFolderText: document.getElementById("dest-folder-text"),
  btnChangeFolder: document.getElementById("btn-change-folder"),
  
  // Wi-Fi Header & Fallback
  btnOpenWifi: document.getElementById("btn-open-wifi"),
  btnWifiFallback: document.getElementById("btn-wifi-fallback"),
  navWifiAction: document.getElementById("nav-wifi-action"),
  
  // Wi-Fi Modal
  wifiModal: document.getElementById("wifi-modal"),
  btnCloseWifi: document.getElementById("btn-close-wifi"),
  btnWifiDone: document.getElementById("btn-wifi-done"),
  wifiQrImg: document.getElementById("wifi-qr-img"),
  wifiUrlText: document.getElementById("wifi-url-text"),
  btnCopyWifiUrl: document.getElementById("btn-copy-wifi-url"),

  // Sidebar navigation
  navModeUsb: document.getElementById("nav-mode-usb"),
  navKdeConnect: document.getElementById("nav-kdeconnect"),
  badgeKdeConnect: document.getElementById("badge-kdeconnect"),
  smartAlbumsList: document.getElementById("smart-albums-list"),
  userAlbumsList: document.getElementById("user-albums-list"),
  albumsCount: document.getElementById("albums-count"),
  badgeDcim: document.getElementById("badge-dcim"),
  badgeAll: document.getElementById("badge-all"),
  badgeVideos: document.getElementById("badge-videos"),
  badgeFavorites: document.getElementById("badge-favorites"),
  badgeTrash: document.getElementById("badge-trash"),
  
  chkConvertHeic: document.getElementById("chk-convert-heic"),
  chkSubfolders: document.getElementById("chk-subfolders"),
  
  // Views
  disconnectedState: document.getElementById("disconnected-state"),
  disconnectedMsg: document.getElementById("disconnected-msg"),
  btnConnectAction: document.getElementById("btn-connect-action"),
  connectSpinner: document.getElementById("connect-spinner"),
  
  // Welcome Cards
  cardActionKde: document.getElementById("card-action-kde"),
  btnCardKde: document.getElementById("btn-card-kde"),
  cardKdeSubtitle: document.getElementById("card-kde-subtitle"),
  cardKdeCount: document.getElementById("card-kde-count"),
  cardActionWifi: document.getElementById("card-action-wifi"),
  btnCardWifi: document.getElementById("btn-card-wifi"),
  
  photosView: document.getElementById("photos-view"),
  currentAlbumTitle: document.getElementById("current-album-title"),
  currentAlbumStats: document.getElementById("current-album-stats"),
  btnSelectAll: document.getElementById("btn-select-all"),
  btnDeselectAll: document.getElementById("btn-deselect-all"),
  btnTransferAction: document.getElementById("btn-transfer-action"),
  transferBtnText: document.getElementById("transfer-btn-text"),
  
  selectionBanner: document.getElementById("selection-banner"),
  selectionCountText: document.getElementById("selection-count-text"),
  btnTransferSelected: document.getElementById("btn-transfer-selected"),
  
  photosGrid: document.getElementById("photos-grid"),
  emptyAlbumState: document.getElementById("empty-album-state"),

  // KDE Connect View
  kdeConnectView: document.getElementById("kdeconnect-view"),
  kdeStats: document.getElementById("kde-stats"),
  kdeDeviceName: document.getElementById("kde-device-name"),
  kdeBannerFolder: document.getElementById("kde-banner-folder"),
  btnKdeRefresh: document.getElementById("btn-kde-refresh"),
  btnKdeSelectAll: document.getElementById("btn-kde-select-all"),
  btnKdeImport: document.getElementById("btn-kde-import"),
  btnOpenKdeFolder: document.getElementById("btn-open-kde-folder"),
  kdeSelectionBanner: document.getElementById("kde-selection-banner"),
  kdeSelectionText: document.getElementById("kde-selection-text"),
  btnKdeImportSelected: document.getElementById("btn-kde-import-selected"),
  kdePhotosGrid: document.getElementById("kde-photos-grid"),
  kdeEmptyState: document.getElementById("kde-empty-state"),
  
  // Transfer Modal
  transferModal: document.getElementById("transfer-modal"),
  transferTitle: document.getElementById("transfer-title"),
  progressBarFill: document.getElementById("progress-bar-fill"),
  progressFilesCount: document.getElementById("progress-files-count"),
  progressSpeed: document.getElementById("progress-speed"),
  progressPercentage: document.getElementById("progress-percentage"),
  progressFilename: document.getElementById("progress-filename"),
  btnCancelTransfer: document.getElementById("btn-cancel-transfer"),
  btnOpenFolder: document.getElementById("btn-open-folder"),
  btnCloseModal: document.getElementById("btn-close-modal"),
  
  // Preview Modal
  previewModal: document.getElementById("preview-modal"),
  btnClosePreview: document.getElementById("btn-close-preview"),
  previewImg: document.getElementById("preview-img"),
  previewFilename: document.getElementById("preview-filename"),
  previewMeta: document.getElementById("preview-meta"),
  btnDownloadSingle: document.getElementById("btn-download-single")
};

// Initialize Application
document.addEventListener("DOMContentLoaded", () => {
  setupEventListeners();
  loadNetworkInfo();
  checkStatus(true);
  loadKdePhotos(false);

  setInterval(() => {
    if (!state.isTransferring) {
      checkStatus(false);
      if (state.viewMode === "kdeconnect") {
        loadKdePhotos(false);
      }
    }
  }, 4000);
});

function setupEventListeners() {
  // Header Tabs
  if (el.tabBtnUsb) el.tabBtnUsb.addEventListener("click", () => switchMode("device"));
  if (el.tabBtnKde) el.tabBtnKde.addEventListener("click", () => switchMode("kdeconnect"));
  if (el.tabBtnWifi) el.tabBtnWifi.addEventListener("click", openWifiModal);

  // Sidebar Modes
  if (el.navModeUsb) el.navModeUsb.addEventListener("click", () => switchMode("device"));
  if (el.navKdeConnect) el.navKdeConnect.addEventListener("click", () => switchMode("kdeconnect"));
  if (el.navWifiAction) el.navWifiAction.addEventListener("click", openWifiModal);

  // Welcome Screen Cards
  if (el.btnCardKde) el.btnCardKde.addEventListener("click", () => switchMode("kdeconnect"));
  if (el.cardActionKde) {
    el.cardActionKde.addEventListener("click", (e) => {
      if (!e.target.closest("button")) switchMode("kdeconnect");
    });
  }

  if (el.btnCardWifi) el.btnCardWifi.addEventListener("click", openWifiModal);
  if (el.cardActionWifi) {
    el.cardActionWifi.addEventListener("click", (e) => {
      if (!e.target.closest("button")) openWifiModal();
    });
  }

  // Device Connect
  if (el.btnReconnect) el.btnReconnect.addEventListener("click", () => handleConnectClick());
  if (el.btnConnectAction) el.btnConnectAction.addEventListener("click", () => handleConnectClick());
  if (el.btnChangeFolder) el.btnChangeFolder.addEventListener("click", handleChangeFolder);
  
  // Wi-Fi Modal
  if (el.btnCloseWifi) el.btnCloseWifi.addEventListener("click", closeWifiModal);
  if (el.btnWifiDone) el.btnWifiDone.addEventListener("click", closeWifiModal);
  if (el.btnCopyWifiUrl) el.btnCopyWifiUrl.addEventListener("click", copyWifiUrl);

  // KDE Connect section
  if (el.btnKdeRefresh) el.btnKdeRefresh.addEventListener("click", () => loadKdePhotos(true));
  if (el.btnKdeSelectAll) el.btnKdeSelectAll.addEventListener("click", toggleKdeSelectAll);
  if (el.btnKdeImport) el.btnKdeImport.addEventListener("click", () => importKdeFiles(null));
  if (el.btnKdeImportSelected) el.btnKdeImportSelected.addEventListener("click", () => importKdeFiles(Array.from(state.selectedKdeFilenames)));
  if (el.btnOpenKdeFolder) el.btnOpenKdeFolder.addEventListener("click", openKdeFolder);

  // iPhone View Selection
  if (el.btnSelectAll) el.btnSelectAll.addEventListener("click", selectAllPhotos);
  if (el.btnDeselectAll) el.btnDeselectAll.addEventListener("click", deselectAllPhotos);
  
  if (el.btnTransferAction) {
    el.btnTransferAction.addEventListener("click", () => {
      if (state.selectedAssetIds.size > 0) {
        startTransfer(Array.from(state.selectedAssetIds));
      } else {
        startTransfer(null);
      }
    });
  }

  if (el.btnTransferSelected) {
    el.btnTransferSelected.addEventListener("click", () => {
      startTransfer(Array.from(state.selectedAssetIds));
    });
  }

  if (el.btnCancelTransfer) el.btnCancelTransfer.addEventListener("click", cancelTransfer);
  if (el.btnOpenFolder) el.btnOpenFolder.addEventListener("click", openDestinationFolder);
  if (el.btnCloseModal) {
    el.btnCloseModal.addEventListener("click", () => {
      el.transferModal.classList.add("hidden");
    });
  }

  if (el.btnClosePreview) {
    el.btnClosePreview.addEventListener("click", () => {
      el.previewModal.classList.add("hidden");
      state.activePreviewAsset = null;
    });
  }

  if (el.btnDownloadSingle) {
    el.btnDownloadSingle.addEventListener("click", () => {
      if (state.activePreviewAsset) {
        el.previewModal.classList.add("hidden");
        if (state.activePreviewAsset.isKde) {
          importKdeFiles([state.activePreviewAsset.filename]);
        } else {
          startTransfer([state.activePreviewAsset.id]);
        }
      }
    });
  }

  // Delegated click for sidebar albums
  if (el.smartAlbumsList) el.smartAlbumsList.addEventListener("click", handleAlbumNavClick);
  if (el.userAlbumsList) el.userAlbumsList.addEventListener("click", handleAlbumNavClick);
}

// Mode Switcher
function switchMode(mode) {
  state.viewMode = mode;

  // Header tabs active state
  if (el.tabBtnUsb) el.tabBtnUsb.classList.toggle("active", mode === "device");
  if (el.tabBtnKde) el.tabBtnKde.classList.toggle("active", mode === "kdeconnect");
  if (el.tabBtnWifi) el.tabBtnWifi.classList.toggle("active", mode === "wifi");

  // Sidebar items active state
  if (el.navModeUsb) el.navModeUsb.classList.toggle("active", mode === "device");
  if (el.navKdeConnect) el.navKdeConnect.classList.toggle("active", mode === "kdeconnect");

  if (mode === "kdeconnect") {
    // Unselect sidebar albums
    document.querySelectorAll("#smart-albums-list .nav-item, #user-albums-list .nav-item").forEach(i => i.classList.remove("active"));
    el.disconnectedState.classList.add("hidden");
    el.photosView.classList.add("hidden");
    el.kdeConnectView.classList.remove("hidden");
    loadKdePhotos(true);
  } else {
    el.kdeConnectView.classList.add("hidden");
    updateDeviceUI();
  }
}

// Network info and QR setup
async function loadNetworkInfo() {
  try {
    const res = await fetch("/api/network-info");
    const data = await res.json();
    if (data.wifi_url) {
      if (el.wifiUrlText) el.wifiUrlText.textContent = data.wifi_url;
      if (el.wifiQrImg) el.wifiQrImg.src = "/api/qr?" + Date.now();
    }
    if (data.kdeconnect) {
      state.kdeInfo = {
        hasKde: data.kdeconnect.has_kdeconnect,
        deviceName: data.kdeconnect.device_name || "Alcides’s iPhone",
        receiveDir: data.kdeconnect.receive_directory || "/home/heracle/Videos",
        isConnected: data.kdeconnect.is_connected
      };
      updateKdeUI();
    }
  } catch (e) {
    console.debug("Error loading network info:", e);
  }
}

function openWifiModal() {
  loadNetworkInfo();
  el.wifiModal.classList.remove("hidden");
}

function closeWifiModal() {
  el.wifiModal.classList.add("hidden");
}

function copyWifiUrl() {
  const url = el.wifiUrlText.textContent;
  navigator.clipboard.writeText(url).then(() => {
    el.btnCopyWifiUrl.textContent = "¡Copiado!";
    setTimeout(() => {
      el.btnCopyWifiUrl.textContent = "Copiar";
    }, 2000);
  });
}

// Check Device & Mount Status
async function checkStatus(initial = false) {
  try {
    const res = await fetch("/api/status");
    const data = await res.json();
    const dev = data.device;
    const wasConnected = state.device.connected && state.device.mounted;

    state.device = {
      connected: dev.connected,
      mounted: dev.mounted,
      name: dev.name || "iPhone",
      locked: dev.locked,
      paired: dev.paired,
      connectionType: dev.connection_type || "usb"
    };

    if (data.kdeconnect) {
      state.kdeInfo.deviceName = data.kdeconnect.device_name || state.kdeInfo.deviceName;
      state.kdeInfo.receiveDir = data.kdeconnect.receive_directory || state.kdeInfo.receiveDir;
      state.kdeInfo.isConnected = data.kdeconnect.is_connected;
      updateKdeUI();
    }

    if (state.viewMode === "device") {
      updateDeviceUI();
      if (state.device.connected && state.device.mounted) {
        if (!wasConnected || initial || state.albums.length === 0) {
          await loadAlbums();
          await loadPhotos(state.currentAlbumId);
        }
      }
    }

  } catch (err) {
    console.warn("Status check failed:", err);
  }
}

function updateDeviceUI() {
  if (state.device.connected && state.device.mounted) {
    if (el.devicePill) {
      el.devicePill.className = "device-pill connected";
      const typeLabel = state.device.connectionType === "network" ? " (Wi-Fi)" : "";
      el.deviceLabel.textContent = `${state.device.name}${typeLabel}`;
    }
    if (state.viewMode === "device") {
      el.disconnectedState.classList.add("hidden");
      el.photosView.classList.remove("hidden");
      el.kdeConnectView.classList.add("hidden");
    }
  } else {
    if (el.devicePill) {
      el.devicePill.className = "device-pill disconnected";
      el.deviceLabel.textContent = "iPhone no detectado";
    }
    if (state.viewMode === "device") {
      el.disconnectedState.classList.remove("hidden");
      el.photosView.classList.add("hidden");
      el.kdeConnectView.classList.add("hidden");
    }
  }
}

function updateKdeUI() {
  if (el.kdeDeviceName) el.kdeDeviceName.textContent = state.kdeInfo.deviceName;
  if (el.kdeBannerFolder) el.kdeBannerFolder.textContent = `Carpeta monitoreada: ${state.kdeInfo.receiveDir}`;
  if (el.cardKdeSubtitle) el.cardKdeSubtitle.textContent = `Fotos recibidas de ${state.kdeInfo.deviceName}`;
}

// Connect / Mount Device
async function handleConnectClick() {
  if (el.btnConnectAction) el.btnConnectAction.disabled = true;
  if (el.connectSpinner) el.connectSpinner.classList.remove("hidden");

  try {
    const res = await fetch("/api/mount", { method: "POST" });
    const data = await res.json();
    if (!data.success) {
      alert("No se pudo conectar: " + data.message);
    } else {
      switchMode("device");
      await checkStatus(true);
    }
  } catch (err) {
    alert("Error al intentar conectar: " + err.message);
  } finally {
    if (el.btnConnectAction) el.btnConnectAction.disabled = false;
    if (el.connectSpinner) el.connectSpinner.classList.add("hidden");
  }
}

// Load Albums
async function loadAlbums() {
  try {
    const res = await fetch("/api/albums");
    const data = await res.json();
    state.albums = data.albums || [];

    const dcimAlbum = state.albums.find(a => a.id === "dcim_all");
    const allAlbum = state.albums.find(a => a.id === "all");
    const videosAlbum = state.albums.find(a => a.id === "videos");
    const favsAlbum = state.albums.find(a => a.id === "favorites");
    const trashAlbum = state.albums.find(a => a.id === "trash");

    if (dcimAlbum && el.badgeDcim) el.badgeDcim.textContent = dcimAlbum.count;
    if (allAlbum && el.badgeAll) el.badgeAll.textContent = allAlbum.count;
    if (videosAlbum && el.badgeVideos) el.badgeVideos.textContent = videosAlbum.count;
    if (favsAlbum && el.badgeFavorites) el.badgeFavorites.textContent = favsAlbum.count;
    if (trashAlbum && el.badgeTrash) el.badgeTrash.textContent = trashAlbum.count;

    const userAlbums = state.albums.filter(a => a.is_user_album);
    if (el.albumsCount) el.albumsCount.textContent = userAlbums.length;
    renderUserAlbums(userAlbums);

  } catch (err) {
    console.error("Error loading albums:", err);
  }
}

function renderUserAlbums(userAlbums) {
  if (!el.userAlbumsList) return;
  el.userAlbumsList.innerHTML = "";
  userAlbums.forEach(album => {
    const li = document.createElement("li");
    li.className = `nav-item ${state.currentAlbumId === album.id ? "active" : ""}`;
    li.dataset.id = album.id;
    li.innerHTML = `
      <div class="nav-icon">
        <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">
          <path d="M22 19a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h5l2 3h9a2 2 0 0 1 2 2z"></path>
        </svg>
      </div>
      <span class="nav-name" title="${escapeHtml(album.title)}">${escapeHtml(album.title)}</span>
      <span class="badge">${album.count}</span>
    `;
    el.userAlbumsList.appendChild(li);
  });
}

// Album Navigation Click
function handleAlbumNavClick(e) {
  const item = e.target.closest(".nav-item");
  if (!item || !item.dataset.id) return;

  switchMode("device");

  document.querySelectorAll(".sidebar .nav-item").forEach(i => i.classList.remove("active"));
  item.classList.add("active");

  const albumId = item.dataset.id;
  const albumObj = state.albums.find(a => a.id === albumId);
  const title = albumObj ? albumObj.title : item.querySelector(".nav-name").textContent;

  state.currentAlbumId = albumId;
  state.currentAlbumTitle = title;
  if (el.currentAlbumTitle) el.currentAlbumTitle.textContent = title;

  loadPhotos(albumId);
}

// Load Photos for Album
async function loadPhotos(albumId) {
  try {
    el.photosGrid.innerHTML = `
      <div style="grid-column: 1/-1; padding: 40px; text-align: center; color: #94a3b8;">
        Cargando fotos del álbum...
      </div>
    `;
    state.selectedAssetIds.clear();

    const res = await fetch(`/api/album/${encodeURIComponent(albumId)}/photos`);
    const data = await res.json();
    state.photos = data.photos || [];

    if (el.currentAlbumStats) el.currentAlbumStats.textContent = `${state.photos.length} elementos`;
    updateSelectionUI();

    renderPhotosGrid();
  } catch (err) {
    el.photosGrid.innerHTML = `<div style="grid-column: 1/-1; padding: 30px; text-align: center; color: #ef4444;">Error al cargar fotos: ${err.message}</div>`;
  }
}

// Render Photo Grid
function renderPhotosGrid() {
  el.photosGrid.innerHTML = "";

  if (state.photos.length === 0) {
    el.emptyAlbumState.classList.remove("hidden");
    return;
  }

  el.emptyAlbumState.classList.add("hidden");

  state.photos.forEach(photo => {
    const card = document.createElement("div");
    card.className = `photo-card ${state.selectedAssetIds.has(photo.id) ? "selected" : ""}`;
    card.dataset.id = photo.id;

    let badgeContent = "";
    if (photo.is_video) {
      const dur = photo.duration ? formatDuration(photo.duration) : "VÍDEO";
      badgeContent = `
        <div class="card-badge">
          <svg viewBox="0 0 24 24" width="12" height="12" fill="currentColor">
            <polygon points="5 3 19 12 5 21 5 3"/>
          </svg>
          ${dur}
        </div>
      `;
    }

    card.innerHTML = `
      <div class="card-checkbox" title="Seleccionar">
        <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="3">
          <polyline points="20 6 9 17 4 12"/>
        </svg>
      </div>
      <img class="photo-thumb" src="/api/thumbnail/${encodeURIComponent(photo.id)}" alt="${escapeHtml(photo.filename)}" loading="lazy">
      <div class="card-badge-format">${photo.ext}</div>
      ${badgeContent}
    `;

    const chk = card.querySelector(".card-checkbox");
    chk.addEventListener("click", (e) => {
      e.stopPropagation();
      toggleSelectPhoto(photo.id, card);
    });

    card.addEventListener("click", () => {
      openPreview(photo);
    });

    el.photosGrid.appendChild(card);
  });
}

function toggleSelectPhoto(id, card) {
  if (state.selectedAssetIds.has(id)) {
    state.selectedAssetIds.delete(id);
    card.classList.remove("selected");
  } else {
    state.selectedAssetIds.add(id);
    card.classList.add("selected");
  }
  updateSelectionUI();
}

function selectAllPhotos() {
  state.photos.forEach(p => state.selectedAssetIds.add(p.id));
  document.querySelectorAll("#photos-grid .photo-card").forEach(c => c.classList.add("selected"));
  updateSelectionUI();
}

function deselectAllPhotos() {
  state.selectedAssetIds.clear();
  document.querySelectorAll("#photos-grid .photo-card").forEach(c => c.classList.remove("selected"));
  updateSelectionUI();
}

function updateSelectionUI() {
  const count = state.selectedAssetIds.size;
  if (count > 0) {
    el.selectionBanner.classList.remove("hidden");
    el.selectionCountText.textContent = `${count} de ${state.photos.length} elementos seleccionados`;
    el.btnDeselectAll.classList.remove("hidden");
    el.btnSelectAll.classList.add("hidden");
    el.transferBtnText.textContent = `Pasar seleccionadas (${count})`;
  } else {
    el.selectionBanner.classList.add("hidden");
    el.btnDeselectAll.classList.add("hidden");
    el.btnSelectAll.classList.remove("hidden");
    el.transferBtnText.textContent = `Pasar álbum completo (${state.photos.length})`;
  }
}

// ----------------------------------------------------
// KDE CONNECT LOGIC
// ----------------------------------------------------
async function loadKdePhotos(showLoading = false) {
  try {
    if (showLoading && el.kdePhotosGrid) {
      el.kdePhotosGrid.innerHTML = `
        <div style="grid-column: 1/-1; padding: 40px; text-align: center; color: #94a3b8;">
          Buscando fotos recibidas de KDE Connect...
        </div>
      `;
    }

    const res = await fetch("/api/kdeconnect/photos");
    const data = await res.json();
    state.kdePhotos = data.photos || [];
    const count = state.kdePhotos.length;

    // Update all badges and counts
    if (el.badgeKdeConnect) el.badgeKdeConnect.textContent = count;
    if (el.tabBadgeKde) el.tabBadgeKde.textContent = count;
    if (el.cardKdeCount) el.cardKdeCount.textContent = `${count} fotos disponibles`;
    if (el.kdeStats) el.kdeStats.textContent = `${count} fotos y vídeos recibidos`;

    if (state.viewMode === "kdeconnect") {
      renderKdePhotosGrid();
    }
  } catch (err) {
    console.error("Error loading KDE Connect photos:", err);
  }
}

function renderKdePhotosGrid() {
  if (!el.kdePhotosGrid) return;
  el.kdePhotosGrid.innerHTML = "";

  if (state.kdePhotos.length === 0) {
    el.kdeEmptyState.classList.remove("hidden");
    return;
  }

  el.kdeEmptyState.classList.add("hidden");

  state.kdePhotos.forEach(item => {
    const card = document.createElement("div");
    const isSelected = state.selectedKdeFilenames.has(item.filename);
    card.className = `photo-card ${isSelected ? "selected" : ""}`;
    card.dataset.filename = item.filename;

    let badgeContent = "";
    if (item.is_video) {
      badgeContent = `
        <div class="card-badge">
          <svg viewBox="0 0 24 24" width="12" height="12" fill="currentColor">
            <polygon points="5 3 19 12 5 21 5 3"/>
          </svg>
          VÍDEO
        </div>
      `;
    }

    const ext = item.filename.split('.').pop().toUpperCase();

    card.innerHTML = `
      <div class="card-checkbox" title="Seleccionar">
        <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="3">
          <polyline points="20 6 9 17 4 12"/>
        </svg>
      </div>
      <img class="photo-thumb" src="/api/kdeconnect/thumbnail/${encodeURIComponent(item.filename)}" alt="${escapeHtml(item.filename)}" loading="lazy">
      <div class="card-badge-format">${ext}</div>
      ${badgeContent}
    `;

    const chk = card.querySelector(".card-checkbox");
    chk.addEventListener("click", (e) => {
      e.stopPropagation();
      toggleSelectKdePhoto(item.filename, card);
    });

    card.addEventListener("click", () => {
      openKdePreview(item);
    });

    el.kdePhotosGrid.appendChild(card);
  });

  updateKdeSelectionUI();
}

function toggleSelectKdePhoto(filename, card) {
  if (state.selectedKdeFilenames.has(filename)) {
    state.selectedKdeFilenames.delete(filename);
    card.classList.remove("selected");
  } else {
    state.selectedKdeFilenames.add(filename);
    card.classList.add("selected");
  }
  updateKdeSelectionUI();
}

function toggleKdeSelectAll() {
  if (state.selectedKdeFilenames.size === state.kdePhotos.length) {
    state.selectedKdeFilenames.clear();
    document.querySelectorAll("#kde-photos-grid .photo-card").forEach(c => c.classList.remove("selected"));
  } else {
    state.kdePhotos.forEach(p => state.selectedKdeFilenames.add(p.filename));
    document.querySelectorAll("#kde-photos-grid .photo-card").forEach(c => c.classList.add("selected"));
  }
  updateKdeSelectionUI();
}

function updateKdeSelectionUI() {
  const count = state.selectedKdeFilenames.size;
  if (count > 0) {
    el.kdeSelectionBanner.classList.remove("hidden");
    el.kdeSelectionText.textContent = `${count} de ${state.kdePhotos.length} fotos seleccionadas`;
    if (el.btnKdeSelectAll) el.btnKdeSelectAll.textContent = "Deseleccionar";
  } else {
    el.kdeSelectionBanner.classList.add("hidden");
    if (el.btnKdeSelectAll) el.btnKdeSelectAll.textContent = "Seleccionar todo";
  }
}

async function importKdeFiles(filenamesList = null) {
  const filesToImport = filenamesList && filenamesList.length > 0 
    ? filenamesList 
    : state.kdePhotos.map(p => p.filename);

  if (filesToImport.length === 0) {
    alert("No hay archivos para importar.");
    return;
  }

  el.transferModal.classList.remove("hidden");
  el.transferTitle.textContent = "Importando y convirtiendo fotos de KDE Connect...";
  el.progressBarFill.style.width = "40%";
  el.progressPercentage.textContent = "Procesando...";
  el.progressFilesCount.textContent = `${filesToImport.length} archivos`;
  el.progressSpeed.textContent = "";
  el.progressFilename.textContent = "Convirtiendo HEIC a JPG y organizando...";
  el.btnCancelTransfer.classList.add("hidden");
  el.btnOpenFolder.classList.add("hidden");
  el.btnCloseModal.classList.add("hidden");

  try {
    const res = await fetch("/api/kdeconnect/import", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        filenames: filesToImport,
        dest_dir: state.destFolder,
        convert_heic: el.chkConvertHeic.checked,
        delete_after: false
      })
    });
    const data = await res.json();

    if (data.success) {
      el.progressBarFill.style.width = "100%";
      el.progressPercentage.textContent = "100%";
      el.transferTitle.textContent = `¡Importación completada! Se guardaron ${data.imported_count} archivos en tu fototeca.`;
      el.progressFilename.textContent = `Guardados en: ${data.target_dir}`;
      el.btnOpenFolder.classList.remove("hidden");
      el.btnCloseModal.classList.remove("hidden");
      state.selectedKdeFilenames.clear();
      updateKdeSelectionUI();
    } else {
      alert("Error al importar: " + (data.message || "Error desconocido"));
      el.transferModal.classList.add("hidden");
    }
  } catch (err) {
    alert("Error de importación: " + err.message);
    el.transferModal.classList.add("hidden");
  }
}

async function openKdeFolder() {
  try {
    await fetch("/api/open-destination", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ dir: state.kdeInfo.receiveDir })
    });
  } catch (e) {
    console.error("Error opening KDE folder:", e);
  }
}

function openKdePreview(item) {
  state.activePreviewAsset = {
    isKde: true,
    filename: item.filename,
    id: item.filename
  };
  el.previewFilename.textContent = item.filename;
  el.previewMeta.textContent = `${formatBytes(item.size)} • ${item.date} • KDE Connect`;
  el.previewImg.src = `/api/kdeconnect/thumbnail/${encodeURIComponent(item.filename)}`;
  el.btnDownloadSingle.textContent = "Importar esta foto a mi Fototeca";
  el.previewModal.classList.remove("hidden");
}

// ----------------------------------------------------
// FOLDER & TRANSFER LOGIC
// ----------------------------------------------------
async function handleChangeFolder() {
  try {
    const res = await fetch("/api/select-folder", { method: "POST" });
    const data = await res.json();
    if (data.selected_dir) {
      state.destFolder = data.selected_dir;
      el.destFolderText.textContent = state.destFolder;
      el.destFolderText.title = state.destFolder;
    }
  } catch (err) {
    console.error("Folder selection failed:", err);
  }
}

async function startTransfer(assetIds = null) {
  const isSelectedOnly = assetIds && assetIds.length > 0;
  const count = isSelectedOnly ? assetIds.length : state.photos.length;

  if (count === 0) {
    alert("No hay fotos para transferir.");
    return;
  }

  el.transferModal.classList.remove("hidden");
  el.transferTitle.textContent = "Transfiriendo archivos a tu computadora...";
  el.progressBarFill.style.width = "0%";
  el.progressPercentage.textContent = "0%";
  el.progressFilesCount.textContent = `0 / ${count}`;
  el.progressSpeed.textContent = "0.0 MB/s";
  el.progressFilename.textContent = "Iniciando transferencia...";
  el.btnCancelTransfer.classList.remove("hidden");
  el.btnOpenFolder.classList.add("hidden");
  el.btnCloseModal.classList.add("hidden");

  state.isTransferring = true;

  try {
    const payload = {
      album_id: isSelectedOnly ? null : state.currentAlbumId,
      album_name: state.currentAlbumTitle,
      asset_ids: isSelectedOnly ? assetIds : [],
      dest_dir: state.destFolder,
      convert_heic: el.chkConvertHeic.checked,
      subfolder_by_album: el.chkSubfolders.checked
    };

    const res = await fetch("/api/transfer/start", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(payload)
    });
    const data = await res.json();

    if (!data.success) {
      alert("Error al iniciar: " + data.message);
      el.transferModal.classList.add("hidden");
      state.isTransferring = false;
      return;
    }

    pollTransferStatus();

  } catch (err) {
    alert("Error de transferencia: " + err.message);
    el.transferModal.classList.add("hidden");
    state.isTransferring = false;
  }
}

function pollTransferStatus() {
  if (state.transferPollInterval) {
    clearInterval(state.transferPollInterval);
  }

  state.transferPollInterval = setInterval(async () => {
    try {
      const res = await fetch("/api/transfer/status");
      const status = await res.json();

      el.progressBarFill.style.width = `${status.progress_pct}%`;
      el.progressPercentage.textContent = `${status.progress_pct}%`;
      el.progressFilesCount.textContent = `${status.transferred_files} / ${status.total_files}`;
      el.progressSpeed.textContent = `${status.speed_mbps} MB/s`;
      el.progressFilename.textContent = status.current_file;

      if (status.state === "completed") {
        clearInterval(state.transferPollInterval);
        state.isTransferring = false;
        el.transferTitle.textContent = "¡Transferencia completada con éxito!";
        el.progressBarFill.style.width = "100%";
        el.progressPercentage.textContent = "100%";
        el.btnCancelTransfer.classList.add("hidden");
        el.btnOpenFolder.classList.remove("hidden");
        el.btnCloseModal.classList.remove("hidden");
      } else if (status.state === "cancelled") {
        clearInterval(state.transferPollInterval);
        state.isTransferring = false;
        el.transferTitle.textContent = "Transferencia cancelada.";
        el.btnCancelTransfer.classList.add("hidden");
        el.btnCloseModal.classList.remove("hidden");
      } else if (status.state === "error") {
        clearInterval(state.transferPollInterval);
        state.isTransferring = false;
        el.transferTitle.textContent = "Ocurrió un error en la transferencia.";
        el.btnCancelTransfer.classList.add("hidden");
        el.btnCloseModal.classList.remove("hidden");
      }
    } catch (err) {
      console.warn("Poll transfer error:", err);
    }
  }, 400);
}

async function cancelTransfer() {
  try {
    await fetch("/api/transfer/cancel", { method: "POST" });
  } catch (err) {
    console.error("Cancel failed:", err);
  }
}

async function openDestinationFolder() {
  try {
    await fetch("/api/open-destination", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ dir: state.destFolder })
    });
  } catch (err) {
    console.error("Open destination error:", err);
  }
}

// Preview Modal
function openPreview(photo) {
  state.activePreviewAsset = photo;
  el.previewFilename.textContent = photo.filename;
  el.previewMeta.textContent = `${photo.width} × ${photo.height} • ${photo.date || "Sin fecha"} • ${photo.ext}`;
  el.previewImg.src = `/api/photo-preview/${encodeURIComponent(photo.id)}`;
  el.btnDownloadSingle.textContent = "Descargar esta foto";
  el.previewModal.classList.remove("hidden");
}

function formatDuration(sec) {
  const m = Math.floor(sec / 60);
  const s = Math.floor(sec % 60);
  return `${m}:${s < 10 ? '0' : ''}${s}`;
}

function formatBytes(bytes) {
  if (!bytes || bytes === 0) return "0 B";
  const k = 1024;
  const sizes = ["B", "KB", "MB", "GB"];
  const i = Math.floor(Math.log(bytes) / Math.log(k));
  return (bytes / Math.pow(k, i)).toFixed(1) + " " + sizes[i];
}

function escapeHtml(str) {
  if (!str) return "";
  return String(str)
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;');
}
