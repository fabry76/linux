#!/usr/bin/env bash
set -euo pipefail

###############################################
# Arguments and environment validation
###############################################
TARGET_USER="${1:-fabri}"
INSTALL_FLATPAK="${2:-y}"
INSTALL_OFFICE="${3:-1}"
DESKTOP_CHOICE="${DESKTOP_CHOICE:-}"

if [[ "$EUID" -ne 0 ]]; then
    echo "ERROR: This script must be run as root (sudo)." >&2
    exit 1
fi

TARGET_HOME="$(getent passwd "$TARGET_USER" | cut -d: -f6)"

if [[ -z "$TARGET_HOME" ]]; then
    echo "ERROR: User $TARGET_USER not found." >&2
    exit 1
fi

###############################################
# Full verbose logging
###############################################
LOG_FILE="$TARGET_HOME/install.log"
runuser -u "$TARGET_USER" -- touch "$LOG_FILE"
exec > >(runuser -u "$TARGET_USER" -- tee -a "$LOG_FILE") 2>&1

if [[ -z "$DESKTOP_CHOICE" ]]; then
    while :; do
        echo "Which desktop environment would you like to install?"
        echo "1) KDE"
        echo "0) None"
        read -rp "Selection [0/1]: " DESKTOP_CHOICE
        [[ "$DESKTOP_CHOICE" =~ ^[01]$ ]] && break
        echo "Please enter 1 for KDE or 0 for none."
    done
fi

case "$DESKTOP_CHOICE" in
    0 | 1)
        ;;
    *)
        echo "ERROR: Invalid desktop choice: $DESKTOP_CHOICE" >&2
        exit 1
        ;;
esac

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GIT_DIR="$(dirname "$SCRIPT_DIR")"

source "$GIT_DIR/questions.sh"
GIT_USER_EMAIL=""
ask_fastgate

install_fonts() {
    local label="$1"
    local src="$2"
    local dst="$3"
    local changed=false
    local fonts font dest

    install -d -m 755 "$dst"

    shopt -s nocaseglob
    fonts=("$src"/*.ttf)
    shopt -u nocaseglob

    if [[ ! -e "${fonts[0]}" ]]; then
        echo "WARNING: No $label TTF fonts found in $src"
        return 0
    fi

    for font in "${fonts[@]}"; do
        dest="$dst/$(basename "$font")"

        if [[ ! -f "$dest" ]] || ! cmp -s "$font" "$dest"; then
            install -m 644 "$font" "$dest"
            changed=true
        fi
    done

    if [[ "$changed" == true ]]; then
        echo "Updating $label font cache..."
        fc-cache -f "$dst"
    else
        echo "$label fonts already up to date."
    fi
}

PACMAN=(pacman -S --needed --noconfirm)

localectl set-keymap it

###############################################
# System update
###############################################
bash "$GIT_DIR/update.sh"

###############################################
# Desktop services
###############################################
DESKTOP_SERVICES=(
    bluez
    bluez-utils
    pipewire
    pipewire-alsa
    pipewire-pulse
    wireplumber
)

"${PACMAN[@]}" "${DESKTOP_SERVICES[@]}"
systemctl enable bluetooth.service

###############################################
# Browsers
###############################################
"${PACMAN[@]}" firefox

###############################################
# Applications and containers
###############################################
"${PACMAN[@]}" \
    vim \
    bash-completion \
    htop \
    fastfetch \
    cronie \
    podman \
    distrobox \
    starship

# Reserve subordinate IDs for rootless containers.
usermod --add-subuids 100000-165535 --add-subgids 100000-165535 "$TARGET_USER"

###############################################
# System utilities
###############################################
"${PACMAN[@]}" \
    openssh \
    wget \
    rclone \
    unrar \
    unzip \
    7zip \
    tar \
    zip \
    fuse2 \
    pciutils \
    bat \
    bind \
    lsof \
    ncdu \
    nmap \
    rsync \
    smartmontools \
    nvme-cli \
    traceroute \
    cabextract \
    inotify-tools \
    ddcutil \
    ethtool \
    mtr \
    tcpdump \
    whois \
    inetutils \
    net-tools \
    plocate \
    appstream

BASHRC="$TARGET_HOME/.bashrc"
if [[ ! -f "$BASHRC" ]] ||
   ! grep -Fq '/usr/share/bash-completion/bash_completion' "$BASHRC"; then
    cat >> "$BASHRC" <<'EOF'

if [[ -r /usr/share/bash-completion/bash_completion ]]; then
    source /usr/share/bash-completion/bash_completion
fi
EOF
    chown "$TARGET_USER:$(id -gn "$TARGET_USER")" "$BASHRC"
fi

systemctl enable plocate-updatedb.timer

###############################################
# Multimedia
###############################################
"${PACMAN[@]}" \
    ffmpeg \
    gst-libav \
    gst-plugins-base \
    gst-plugins-good \
    gst-plugins-bad \
    gst-plugins-ugly \
    ffmpegthumbnailer \
    sof-firmware \
    lsp-plugins-lv2

if grep -qs 0x8086 /sys/class/drm/card*/device/vendor 2>/dev/null; then
    "${PACMAN[@]}" intel-media-driver
fi

###############################################
# Fonts and icons
###############################################
"${PACMAN[@]}" \
    noto-fonts \
    noto-fonts-cjk \
    noto-fonts-emoji \
    ttf-ubuntu-font-family \
    ttf-opensans \
    ttf-carlito \
    ttf-caladea \
    ttf-liberation \
    ttf-inconsolata \
    ttf-dejavu \
    adobe-source-code-pro-fonts \
    adobe-source-sans-fonts \
    adobe-source-serif-fonts \
    ttf-jetbrains-mono-nerd \
    papirus-icon-theme

###############################################
# Networking and mDNS
###############################################
"${PACMAN[@]}" nss-mdns avahi
systemctl enable avahi-daemon.service
grep -q mdns_minimal /etc/nsswitch.conf ||
    sed -i 's/resolve/mdns_minimal [NOTFOUND=return] resolve/' /etc/nsswitch.conf

"${PACMAN[@]}" ufw
systemctl enable ufw.service
ufw default deny incoming
ufw default allow outgoing
ufw --force enable

###############################################
# Printing and scanning
###############################################
"${PACMAN[@]}" \
    cups \
    cups-pdf \
    sane \
    sane-airscan

systemctl enable cups.service

if [[ -n "$(systemctl list-unit-files --no-legend cups-browsed.service)" ]]; then
    systemctl disable cups-browsed.service
fi

AIRSCAN_CONF="/etc/sane.d/airscan.conf"

if ! grep -qE '^[[:space:]]*scanner[[:space:]]*=' "$AIRSCAN_CONF"; then
    sed -i \
        '/^\[devices\]$/a scanner = http://192.168.1.10/eSCL' \
        "$AIRSCAN_CONF"
fi

if [[ -f /etc/cups/cups-pdf.conf ]]; then
    sed -i "s|^#\{0,1\}Out .*|Out $TARGET_HOME/Documents|" /etc/cups/cups-pdf.conf
fi

###############################################
# Fastgate SMB client
###############################################
"${PACMAN[@]}" cifs-utils smbclient

###############################################
# Firmware and CPU services
###############################################
if grep -qs GenuineIntel /proc/cpuinfo; then
    "${PACMAN[@]}" thermald
    systemctl enable thermald.service
fi

###############################################
# s2idle sleep configuration
###############################################
install -d -m 755 /etc/systemd/sleep.conf.d

cat > /etc/systemd/sleep.conf.d/freeze.conf <<'EOF'
[Sleep]
SuspendState=freeze
EOF

###############################################
# Plymouth splash
###############################################
PLYMOUTH_BACKGROUND="$GIT_DIR/etc/arch-linux/arch.png"
if [[ ! -f "$PLYMOUTH_BACKGROUND" ]]; then
    echo "ERROR: Plymouth background not found: $PLYMOUTH_BACKGROUND" >&2
    exit 1
fi

PLYMOUTH_WATERMARK="/usr/share/plymouth/themes/spinner/watermark.png"
# Replace the unowned watermark left behind by an earlier run.
"${PACMAN[@]}" --overwrite "$PLYMOUTH_WATERMARK" plymouth

install -D -m 644 "$PLYMOUTH_BACKGROUND" \
    /usr/share/plymouth/themes/spinner/background-tile.png
plymouth-set-default-theme -R spinner

###############################################
# Fastgate setup
###############################################
if [[ "$RUN_FASTGATE" =~ ^[Yy]$ ]]; then
    bash "$GIT_DIR/fastgate.sh" "$TARGET_USER"
    install_fonts "Ubuntu" "$TARGET_HOME/Fastgate/Varie/fonts/ubuntu" \
        "/usr/local/share/fonts/ubuntu"
    install_fonts "MS Core" "$TARGET_HOME/Fastgate/Varie/fonts/ms-fonts" \
        "/usr/local/share/fonts/ms-fonts"
fi

###############################################
# Git identity
###############################################
CURRENT_GIT_USER_NAME="$(
    runuser -u "$TARGET_USER" -- env HOME="$TARGET_HOME" \
        git config --global --get user.name 2>/dev/null || true
)"

if [[ -z "$CURRENT_GIT_USER_NAME" ]]; then
    runuser -u "$TARGET_USER" -- env HOME="$TARGET_HOME" \
        git config --global user.name "fabry76"
fi

if [[ -n "$GIT_USER_EMAIL" ]]; then
    runuser -u "$TARGET_USER" -- env HOME="$TARGET_HOME" \
        git config --global user.email "$GIT_USER_EMAIL"
fi

if [[ "$DESKTOP_CHOICE" == "1" ]]; then
    bash "$SCRIPT_DIR/kde.sh" \
        "$TARGET_USER" "$INSTALL_FLATPAK" "$INSTALL_OFFICE"
else
    echo "No desktop selected; skipping KDE installation."
fi

bash "$SCRIPT_DIR/hard_arch.sh"

###############################################
# User session setup
###############################################
USER_SCRIPT="$GIT_DIR/user_customization.sh"
if [[ -f "$USER_SCRIPT" ]]; then
    runuser -u "$TARGET_USER" -- env \
        HOME="$TARGET_HOME" \
        DESKTOP_CHOICE="$DESKTOP_CHOICE" \
        DISTRO=arch \
        DISTROBOX=y \
        RUN_FASTGATE="$RUN_FASTGATE" \
        GIT_USER_EMAIL="$GIT_USER_EMAIL" \
        bash "$USER_SCRIPT"
fi

echo "Arch setup complete. Reboot to apply changes."