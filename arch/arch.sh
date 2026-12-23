#!/usr/bin/env bash
set -euo pipefail

###############################################
# Arguments
###############################################
TARGET_USER="${1:-fabri}"

if [[ "$EUID" -ne 0 ]]; then
    echo "ERROR: This script must be run as root (sudo)." >&2
    exit 1
fi

TARGET_HOME="$(getent passwd "$TARGET_USER" | cut -d: -f6)"

if [[ -z "$TARGET_HOME" ]]; then
    echo "ERROR: User $TARGET_USER not found." >&2
    exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GIT_DIR="$(dirname "$SCRIPT_DIR")"

DISTRO=arch
export DISTRO

source "$GIT_DIR/questions.sh"
run_installer_questions
export DESKTOP_CHOICE

PACMAN=(pacman -S --needed --noconfirm)

localectl set-keymap it

###############################################
# System update
###############################################
pacman -Syyu --noconfirm
bash "$GIT_DIR/update.sh"

###############################################
# Desktop environment
###############################################
case "$DESKTOP_CHOICE" in
    1)
        bash "$SCRIPT_DIR/kde.sh" "$TARGET_USER"
        ;;
    2)
        # TODO: replace with gnome.sh once it exists
        echo "GNOME is not available on Arch yet; skipping desktop installation."
        ;;
    0)
        echo "No desktop selected; skipping desktop installation."
        ;;
    *)
        echo "ERROR: Unsupported desktop choice: $DESKTOP_CHOICE" >&2
        exit 1
        ;;
esac

###############################################
# Office suite
###############################################
if [[ "$INSTALL_FLATPAK" =~ ^[Yy]$ ]] || [[ "$INSTALL_OFFICE" == "1" ]]; then
    bash "$GIT_DIR/flatpak.sh" "$TARGET_USER" "$INSTALL_OFFICE"
fi

case "$INSTALL_OFFICE" in
    1)
        echo "ONLYOFFICE Flatpak installation completed."
        ;;
    2)
        echo "Nextcloud Office is not available through Arch repositories."
        echo "Skipping Nextcloud Office installation on Arch."
        ;;
    3)
        echo "Skipping office suite installation."
        ;;
esac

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
for browser in "${BROWSERS[@]}"; do
    browser="${browser// /}"

    case "$browser" in
        1) bash "$GIT_DIR/brave.sh" ;;
        2) bash "$GIT_DIR/chrome.sh" ;;
        3) bash "$GIT_DIR/firefox.sh" ;;
    esac
done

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
    starship

if [[ "$DISTROBOX" == "y" ]]; then
    "${PACMAN[@]}" distrobox
fi

# Reserve subordinate IDs for rootless containers.
if [[ "$DISTROBOX" == "y" ]]; then
    usermod --add-subuids 100000-165535 --add-subgids 100000-165535 "$TARGET_USER"
fi

###############################################
# System utilities
###############################################
"${PACMAN[@]}" \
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
    udisks2 \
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
    sane-airscan \
    system-config-printer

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
# Plymouth theme
###############################################
plymouth-set-default-theme -R spinner

###############################################
# Fastgate setup
###############################################
if [[ "$RUN_FASTGATE" =~ ^[Yy]$ ]]; then
    "${PACMAN[@]}" cifs-utils smbclient
    bash "$GIT_DIR/fastgate.sh" "$TARGET_USER"
    runuser -u "$TARGET_USER" -- env HOME="$TARGET_HOME" \
        git config --global user.email "$GIT_USER_EMAIL"
fi

###############################################
# Fonts and icons
###############################################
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

if [[ "$RUN_FASTGATE" =~ ^[Yy]$ ]]; then
    install_fonts "Ubuntu"   "$TARGET_HOME/Fastgate/Varie/fonts/ubuntu"   "/usr/local/share/fonts/ubuntu"
    install_fonts "MS Core"  "$TARGET_HOME/Fastgate/Varie/fonts/ms-fonts" "/usr/local/share/fonts/ms-fonts"
fi

###############################################
# System hardening
###############################################
if [[ "$RUN_HARDENING" =~ ^[Yy]$ ]]; then
    bash "$SCRIPT_DIR/hard_arch.sh"
else
    echo "Skipping system hardening."
fi

echo "Arch setup complete. Reboot to apply changes."

###############################################
# User session configuration
###############################################
USER_SCRIPT="$GIT_DIR/user_customization.sh"

if [[ -f "$USER_SCRIPT" ]]; then
    echo "Running user session script: $USER_SCRIPT"
    runuser -u "$TARGET_USER" -- env \
        HOME="$TARGET_HOME" \
        XDG_RUNTIME_DIR="/run/user/$(id -u "$TARGET_USER")" \
        DESKTOP_CHOICE="$DESKTOP_CHOICE" \
        DISTRO=arch \
        DISTROBOX="$DISTROBOX" \
        INSTALL_FLATPAK="$INSTALL_FLATPAK" \
        RUN_FASTGATE="$RUN_FASTGATE" \
        GIT_USER_EMAIL="$GIT_USER_EMAIL" \
        bash "$USER_SCRIPT"
fi