#!/usr/bin/env bash
set -euo pipefail

###############################################
# Arguments and environment validation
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
)

"${PACMAN[@]}" "${KDE_SUPPORT[@]}"

###############################################
# Login manager and desktop target
###############################################
systemctl enable --force plasmalogin.service
systemctl enable power-profiles-daemon.service
systemctl set-default graphical.target

echo "KDE setup complete."
