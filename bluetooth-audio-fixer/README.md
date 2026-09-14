# Configurador y Optimizador de Audio Bluetooth 🎧

Aplicación nativa moderna en **GTK4 / Libadwaita** para Linux (PipeWire / WirePlumber) que fuerza y optimiza la calidad de audio en audífonos Bluetooth a máxima fidelidad (**A2DP / SBC-XQ / LDAC / aptX / AAC**), evitando que el sistema degrade el sonido a la baja calidad de manos libres (HSP/HFP) al detectar un micrófono.

---

## 🚀 Características
- ⚡ **Optimización en 1 Clic:** Selecciona automáticamente el mejor códec estéreo disponible (LDAC, aptX HD, SBC-XQ de alta tasa de bits o AAC).
- 🛡️ **Protección de calidad:** Bloquea el cambio automático de WirePlumber al perfil de baja fidelidad (*headset/handsfree*).
- 🔄 **Reconexión y diagnóstico:** Función para reconectar dispositivos atascados y prueba de canales de audio estéreo (izquierdo y derecho).
- 🔋 **Estado de batería y códec:** Muestra el nivel de batería y el códec activo en tiempo real.
- 💻 **Modo CLI / Automatización:** Permite optimizar sin abrir la interfaz usando `bluetooth-audio-fixer --fix` (ideal para accesos directos o scripts de inicio).

---

## 📦 Estructura de la carpeta
```
bluetooth-audio-fixer/
├── bin/
│   └── bluetooth-audio-fixer         # Script ejecutable principal (Python + GTK4)
├── config/
│   └── 50-bluetooth.conf             # Configuración persistente para WirePlumber
├── icons/
│   └── bluetooth-audio-fixer.svg     # Icono SVG de la aplicación
├── bluetooth-audio-fixer.desktop     # Acceso directo para el launcher de aplicaciones
├── install.sh                        # Script instalador automático
└── README.md
```

---

## 🛠️ Instalación en cualquier máquina

1. **Instalar dependencias necesarias:**
   ```bash
   # En Ubuntu / Debian / Pop!_OS:
   sudo apt update
   sudo apt install -y python3-gi gir1.2-adw-1 libadwaita-1-0 wireplumber pipewire-audio libspa-0.2-bluetooth bluez
   ```

2. **Ejecutar el instalador:**
   ```bash
   cd dotfiles/bluetooth-audio-fixer
   chmod +x install.sh
   ./install.sh
   ```

El instalador colocará automáticamente:
- El ejecutable en `~/.local/bin/bluetooth-audio-fixer`
- El lanzador `.desktop` en `~/.local/share/applications/`
- El icono en `~/.local/share/icons/hicolor/scalable/apps/`
- La configuración de WirePlumber en `~/.config/wireplumber/wireplumber.conf.d/`

---

## 🖥️ Uso

### Desde el Lanzador (GNOME / App Launcher)
Busca **"Configurador de Audio Bluetooth"** en tu lista de aplicaciones.

### Desde la Terminal
- Abrir interfaz gráfica:
  ```bash
  bluetooth-audio-fixer
  ```
- Optimizar automáticamente en segundo plano:
  ```bash
  bluetooth-audio-fixer --fix
  ```
