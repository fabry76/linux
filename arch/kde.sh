#!/usr/bin/env bash
set -euo pipefail

###############################################
# Arguments and environment validation
###############################################
TARGET_USER="${1:-fabri}"
INSTALL_FLATPAK="${2:-y}"
INSTALL_OFFICE="${3:-1}"
RUN_FASTGATE="${4:-n}"
GIT_USER_EMAIL="${5:-}"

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
PACMAN=(pacman -S --needed --noconfirm)

###############################################
# KDE Plasma and applications
###############################################
"${PACMAN[@]}" plasma-meta

KDE_APPS=(
    konsole
    dolphin
    ark
    kate
    isoimagewriter
    kolourpaint
    gwenview
    okular
    kcolorchooser
    kcharselect
    krecorder
    skanpage
    kclock
    kamoso
    kalk
    filelight
    mpv
    transmission-qt
    partitionmanager
    kwalletmanager
    kdegraphics-thumbnailers
    kio-extras
)

"${PACMAN[@]}" "${KDE_APPS[@]}"

KDE_SUPPORT=(
    power-profiles-daemon
    dmidecode
    geoclue
    udisks2
)

"${PACMAN[@]}" "${KDE_SUPPORT[@]}"

###############################################
# Login manager and desktop target
###############################################
systemctl enable --force plasmalogin.service
systemctl enable power-profiles-daemon.service
systemctl set-default graphical.target

###############################################
# Flatpak
###############################################
if [[ "$INSTALL_FLATPAK" =~ ^[Yy]$ ]] || [[ "$INSTALL_OFFICE" == "1" ]]; then
    DESKTOP_CHOICE=1 bash "$GIT_DIR/flatpak.sh" \
        "$TARGET_USER" "$INSTALL_OFFICE"
fi

###############################################
# KDE user session setup
###############################################
USER_SCRIPT="$GIT_DIR/user_customization.sh"
if [[ -f "$USER_SCRIPT" ]]; then
    runuser -u "$TARGET_USER" -- env \
        HOME="$TARGET_HOME" \
        DESKTOP_CHOICE=1 \
        DISTRO=arch \
        DISTROBOX=y \
        RUN_FASTGATE="$RUN_FASTGATE" \
        GIT_USER_EMAIL="$GIT_USER_EMAIL" \
        bash "$USER_SCRIPT"
fi

echo "KDE setup complete."
