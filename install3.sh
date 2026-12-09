#!/bin/bash

# ==============================================================================
# 🚀 Ubuntu Dotfiles & Environment Installer (install3.sh)
# Replicates the current custom environment: Zsh + Starship + Kitty + LazyVim
# ==============================================================================

# Exit immediately if a command exits with a non-zero status
set -e

# --- Color Definitions ---
GREEN='\033[0;32m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m' # No Color
BOLD='\033[1m'

# --- Print Helpers ---
info() {
    echo -e "${CYAN}${BOLD}[INFO]${NC} $1"
}

success() {
    echo -e "${GREEN}${BOLD}[SUCCESS]${NC} $1"
}

warn() {
    echo -e "${YELLOW}${BOLD}[WARNING]${NC} $1"
}

error() {
    echo -e "${RED}${BOLD}[ERROR]${NC} $1"
}

echo -e "${BLUE}${BOLD}======================================================================${NC}"
echo -e "${BLUE}${BOLD}   ✨ Replicating Ubuntu Configuration (Zsh, Kitty, Neovim, Starship) ✨ ${NC}"
echo -e "${BLUE}${BOLD}======================================================================${NC}"

# Resolve the directory where the script is located
SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
info "Script directory resolved to: ${BOLD}$SCRIPT_DIR${NC}"

# --------------------------------------------------
# 📦 1. Update system repositories
# --------------------------------------------------
info "Updating package lists..."
sudo apt update -y

# --------------------------------------------------
# 🛠️ 2. Install essential build and CLI tools
# --------------------------------------------------
info "Installing build essentials and main CLI utilities..."
sudo apt install -y \
    build-essential \
    curl \
    wget \
    unzip \
    git \
    xclip \
    zsh \
    fzf \
    chafa

# --------------------------------------------------
# 🐍 3. Install Python 3 development and pip environment
# --------------------------------------------------
info "Installing Python3 dev and pip tools..."
sudo apt install -y python3-pip python3-dev python3-venv

# --------------------------------------------------
# 🐚 4. Install custom shell & terminal tools
# --------------------------------------------------
info "Installing custom CLI styling tools and Kitty terminal..."
sudo apt install -y lsd bat kitty

# Set up bat symlink (Ubuntu installs it as batcat)
info "Creating symlink for bat..."
mkdir -p ~/.local/bin
ln -sf /usr/bin/batcat ~/.local/bin/bat

# --------------------------------------------------
# 🎨 5. Install GUI / Desktop Customization Tools
# --------------------------------------------------
info "Installing Gnome Tweaks and Extension Manager..."
sudo apt install -y gnome-tweaks gnome-shell-extension-manager

# --------------------------------------------------
# 🧪 6. Install XCB / window manager dependencies
# --------------------------------------------------
info "Installing XCB and UI development libraries..."
sudo apt install -y \
    libxcb1-dev \
    libxcb-render0-dev \
    libxcb-shape0-dev \
    libxcb-xfixes0-dev \
    libxkbcommon-dev \
    libdbus-1-dev \
    libasound2-dev \
    libpulse-dev \
    libxcb-cursor-dev \
    libx11-xcb-dev \
    libgl1-mesa-dev \
    libxcb-ewmh-dev \
    libxcb-icccm4-dev \
    libxcb-keysyms1-dev \
    libxcb-randr0-dev \
    libxcb-util0-dev \
    libxcb-xinerama0-dev \
    libxcb-xtest0-dev

# --------------------------------------------------
# 🔌 7. Install Zsh syntax-highlighting & autosuggestions
# --------------------------------------------------
info "Installing Zsh shell helper plugins..."
sudo apt install -y zsh-syntax-highlighting zsh-autosuggestions

# --------------------------------------------------
# 🚀 8. Install Starship Prompt
# --------------------------------------------------
info "Installing Starship Prompt..."
curl -sS https://starship.rs/install.sh | sh -s -- --yes

# --------------------------------------------------
# 🧠 9. Install Neovim (Latest AppImage)
# --------------------------------------------------
info "Downloading and installing latest Neovim AppImage..."
curl -LO https://github.com/neovim/neovim/releases/latest/download/nvim-linux-x86_64.appimage
chmod u+x nvim-linux-x86_64.appimage
sudo mv nvim-linux-x86_64.appimage /usr/local/bin/nvim
success "Neovim installed successfully."

# --------------------------------------------------
# 🔤 10. Install JetBrainsMono Nerd Font (needed by Kitty)
# --------------------------------------------------
info "Downloading and installing JetBrainsMono Nerd Font..."
mkdir -p ~/.local/share/fonts
cd /tmp
wget -q --show-progress https://github.com/ryanoasis/nerd-fonts/releases/latest/download/JetBrainsMono.zip
unzip -o JetBrainsMono.zip -d ~/.local/share/fonts/
rm JetBrainsMono.zip
fc-cache -fv
cd "$SCRIPT_DIR"
success "JetBrainsMono Nerd Font installed successfully."

# --------------------------------------------------
# ⚙️ 11. Copy configurations from dotfiles repository
# --------------------------------------------------
info "Deploying configuration files..."

# sudo-plugin
if [ -d "$SCRIPT_DIR/sudo-plugin" ]; then
    info "Installing sudo-plugin..."
    sudo cp -r "$SCRIPT_DIR/sudo-plugin" /usr/share/
else
    warn "sudo-plugin directory not found in dotfiles."
fi

# Kitty configuration
info "Configuring Kitty terminal..."
mkdir -p ~/.config/kitty
if [ -d "$SCRIPT_DIR/kitty" ]; then
    cp -r "$SCRIPT_DIR/kitty/"* ~/.config/kitty/
    # Comando para cambiar de tema: kitty-theme [nombre|next|list]
    mkdir -p ~/.local/bin
    install -m 755 "$SCRIPT_DIR/kitty/kitty-theme" ~/.local/bin/kitty-theme
else
    warn "Kitty configuration not found in dotfiles."
fi

# Zsh configuration
info "Deploying Zsh configuration..."
cp "$SCRIPT_DIR/.zshrc" ~/
mkdir -p ~/.config/zsh
cp "$SCRIPT_DIR/zsh/"*.zsh ~/.config/zsh/
sudo ln -sf ~/.zshrc /root/.zshrc

# Starship configuration
info "Deploying Starship configuration..."
cp "$SCRIPT_DIR/starship.toml" ~/.config/
mkdir -p ~/.config/starship
cp "$SCRIPT_DIR/starship/dir_rainbow.sh" ~/.config/starship/
chmod +x ~/.config/starship/dir_rainbow.sh

# Neovim (LazyVim) Configuration
info "Setting up Neovim configuration..."
if [ -d "$SCRIPT_DIR/nvim" ]; then
    # Clone LazyVim starter if configuration doesn't exist
    if [ ! -d ~/.config/nvim ]; then
        git clone https://github.com/LazyVim/starter ~/.config/nvim
    fi
    # Copy our custom configuration over
    cp -r "$SCRIPT_DIR/nvim/"* ~/.config/nvim/
    success "Neovim configuration copied successfully."
else
    warn "Neovim configuration not found in dotfiles."
fi

# --------------------------------------------------
# 📊 Extensions para GNOME Shell
# --------------------------------------------------
if command -v gnome-extensions >/dev/null 2>&1; then
    info "Deploying AI Usage GNOME extension..."
    "$SCRIPT_DIR/gnome-ai-usage/install.sh" || warn "AI Usage extension failed to install"
    info "Deploying Wi-Fi Hotspot GNOME extension..."
    "$SCRIPT_DIR/gnome-wifi-hotspot/install.sh" || warn "Wi-Fi Hotspot extension failed to install"
    info "Deploying Utilities Hub GNOME extension..."
    "$SCRIPT_DIR/gnome-utilities-hub/install.sh" || warn "Utilities Hub extension failed to install"
fi

# --------------------------------------------------
# 🐚 12. Set Zsh as the default shell
# --------------------------------------------------
info "Setting Zsh as default shell..."
chsh -s $(which zsh)
sudo chsh -s $(which zsh)

# --------------------------------------------------
# 🔐 13. Git & SSH Config
# --------------------------------------------------
info "Configuring Git globally..."
git config --global user.name "luisAlcides"
git config --global user.email "luisalcidesblandon@gmail.com"

# Set up SSH key if not already present
if [ ! -f ~/.ssh/id_rsa ]; then
    info "Generating SSH key..."
    ssh-keygen -t rsa -b 4096 -C "luisalcidesblandon@gmail.com" -f ~/.ssh/id_rsa -N ""
    eval "$(ssh-agent -s)"
    ssh-add ~/.ssh/id_rsa
    success "New SSH key generated:"
    cat ~/.ssh/id_rsa.pub
else
    info "SSH key already exists. Skipping generation."
fi

echo -e "${BLUE}${BOLD}======================================================================${NC}"
success "Ubuntu configuration replicated successfully!"
info "Please restart your machine or log out and back in to apply all changes."
echo -e "${BLUE}${BOLD}======================================================================${NC}"
