#!/usr/bin/env bash
# Mint Makeover — instala y aplica el setup estilo macOS + terminal moderna + Albert
# Corré esto vos mismo en tu terminal: bash ~/mint-makeover.sh
set -e

step() { echo -e "\n\033[1;36m▶ $1\033[0m"; }

step "Fase 1/8 — Paquetes del sistema"
sudo apt update
sudo apt install -y git zsh kitty neovim fzf bat lsd \
    zsh-autosuggestions zsh-syntax-highlighting plank \
    fonts-jetbrains-mono fonts-inter dconf-cli unzip gnupg curl \
    sassc libxml2-utils

step "Fase 2/8 — Repositorio oficial de Albert (OBS)"
curl -fsSL "https://download.opensuse.org/repositories/home:/manuelschneid3r/xUbuntu_24.04/Release.key" \
    | gpg --dearmor | sudo tee /etc/apt/trusted.gpg.d/home-manuelschneid3r.gpg > /dev/null
echo 'deb https://download.opensuse.org/repositories/home:/manuelschneid3r/xUbuntu_24.04/ /' \
    | sudo tee /etc/apt/sources.list.d/home-manuelschneid3r.list > /dev/null
sudo apt update
sudo apt install -y albert

step "Fase 3/8 — zsh como shell por defecto"
if [ "$SHELL" != "$(which zsh)" ]; then
    chsh -s "$(which zsh)"
    echo "Shell por defecto cambiado a zsh (tenés que cerrar sesión para que aplique)."
else
    echo "zsh ya es tu shell por defecto."
fi

step "Fase 4/8 — Tema WhiteSur (GTK + iconos + cursores + plank)"
mkdir -p ~/mint-makeover-src && cd ~/mint-makeover-src

[ -d WhiteSur-gtk-theme/.git ]   || { rm -rf WhiteSur-gtk-theme;   git clone --depth=1 https://github.com/vinceliuice/WhiteSur-gtk-theme.git; }
[ -d WhiteSur-icon-theme/.git ]  || { rm -rf WhiteSur-icon-theme;  git clone --depth=1 https://github.com/vinceliuice/WhiteSur-icon-theme.git; }
[ -d WhiteSur-cursors/.git ]     || { rm -rf WhiteSur-cursors;     git clone --depth=1 https://github.com/vinceliuice/WhiteSur-cursors.git; }

( cd WhiteSur-gtk-theme  && ./install.sh -c dark -t default -m -o normal )
( cd WhiteSur-icon-theme && ./install.sh )
( cd WhiteSur-cursors    && ./install.sh )

step "Fase 5/8 — Nerd Font (JetBrainsMono, para los iconos de starship/lsd)"
mkdir -p ~/.local/share/fonts
if [ ! -f /tmp/JetBrainsMonoNF.zip ]; then
    curl -sL -o /tmp/JetBrainsMonoNF.zip "https://github.com/ryanoasis/nerd-fonts/releases/download/v3.5.1/JetBrainsMono.zip"
fi
unzip -o -q /tmp/JetBrainsMonoNF.zip -d ~/.local/share/fonts
fc-cache -f ~/.local/share/fonts > /dev/null

step "Fase 6/8 — starship (prompt)"
if ! command -v starship >/dev/null 2>&1; then
    curl -sS https://starship.rs/install.sh | sh -s -- -y -b ~/.local/bin
fi

step "Fase 7/8 — Aplicar tema al escritorio Cinnamon"
GTK_THEME_NAME=$(ls ~/.themes 2>/dev/null | grep -i "whitesur.*dark" -m1 || ls ~/.themes 2>/dev/null | grep -i whitesur -m1 || true)
ICON_THEME_NAME=$(ls ~/.local/share/icons 2>/dev/null | grep -i "whitesur-dark" -m1 || ls ~/.local/share/icons 2>/dev/null | grep -i whitesur -m1 || true)

if [ -n "$GTK_THEME_NAME" ]; then
    gsettings set org.cinnamon.desktop.interface gtk-theme "$GTK_THEME_NAME"
    gsettings set org.cinnamon.theme name "$GTK_THEME_NAME"
    gsettings set org.cinnamon.desktop.wm.preferences theme "$GTK_THEME_NAME"
    echo "GTK/Cinnamon theme: $GTK_THEME_NAME"
else
    echo "⚠️  No se detectó el tema GTK instalado, revisá ~/.themes manualmente."
fi

if [ -n "$ICON_THEME_NAME" ]; then
    gsettings set org.cinnamon.desktop.interface icon-theme "$ICON_THEME_NAME"
    echo "Icon theme: $ICON_THEME_NAME"
fi

gsettings set org.cinnamon.desktop.interface cursor-theme "WhiteSur-cursors"
gsettings set org.cinnamon.desktop.interface font-name "Inter 10"

step "Fase 8/8 — Plank como dock (autostart)"
mkdir -p ~/.config/autostart
[ -f /usr/share/applications/plank.desktop ] && cp -f /usr/share/applications/plank.desktop ~/.config/autostart/
pkill plank 2>/dev/null || true
nohup plank >/dev/null 2>&1 &
disown

echo -e "\n\033[1;32m✅ Listo.\033[0m Pasos manuales que quedan (2 minutos):"
echo "  1. Cerrá sesión y volvé a entrar (para que zsh sea tu shell y el tema Cinnamon termine de aplicar en todas las ventanas)."
echo "  2. Click derecho en el dock de Plank → Preferences → elegí el tema 'WhiteSur-dark' y posición 'Bottom/Center' si no quedó así."
echo "  3. Abrí Albert (buscalo en el menú), andá a Settings → Hotkey y poné Ctrl+Espacio."
echo "  4. En kitty, la fuente y el tema Catppuccin Mocha ya están en ~/.config/kitty/kitty.conf — abrí una terminal nueva."
