#!/usr/bin/env bash
set -euo pipefail

###############################################
# Root check
###############################################
if [[ "$EUID" -ne 0 ]]; then
    echo "Run as root (sudo)"
    exit 1
fi

###############################################
# Functions
###############################################
write_if_changed() {
    local file="$1"
    local content="$2"

    if [[ -f "$file" ]] && printf "%s" "$content" | cmp -s - "$file"; then
        return 0
    fi

    printf "%s" "$content" > "$file"
}

###############################################
# System update command
###############################################
UPDATE_SCRIPT="$(cat <<'EOF'
#!/usr/bin/env bash
set -euo pipefail

###############################################
# Root check
###############################################
if [[ "$EUID" -ne 0 ]]; then
    echo "Please run: sudo update"
    exit 1
fi

###############################################
# Colors (one per update command)
###############################################
BOLD='\033[1m'
RESET='\033[0m'
YELLOW='\033[1;33m'

C_APT='\033[1;38;5;91m'        # dark purple
C_DNF='\033[1;38;5;33m'        # blue
C_PACMAN='\033[1;38;5;220m'    # gold
C_SNAP='\033[1;38;5;208m'      # orange
C_FLATPAK='\033[1;38;5;42m'    # green
C_DISTROBOX='\033[1;38;5;205m' # pink

###############################################
# Detect installed package managers
###############################################
has() { command -v "$1" >/dev/null 2>&1; }

HAS_APT=false;       has apt-get   && HAS_APT=true
HAS_DNF=false;       has dnf       && HAS_DNF=true
HAS_PACMAN=false;    has pacman    && HAS_PACMAN=true
HAS_SNAP=false;      has snap      && HAS_SNAP=true
HAS_FLATPAK=false;   has flatpak   && HAS_FLATPAK=true
HAS_DISTROBOX=false; has distrobox && HAS_DISTROBOX=true

###############################################
# Functions
###############################################
step() {
    local color="$1"
    local text="$2"
    echo
    echo -e "${color}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${RESET}"
    echo -e "${color}  ${text}${RESET}"
    echo -e "${color}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${RESET}"
}

done_msg() {
    local color="$1"
    local text="$2"
    echo -e "${color}✓ ${text}${RESET}"
}

###############################################
# Header
###############################################
clear

echo -e "${BOLD}"
echo "  System Update"
echo -e "${RESET}"
echo "  $(date '+%A, %d %B %Y - %H:%M')"

REBOOT_NEEDED=false

###############################################
# APT
###############################################
if $HAS_APT; then
    step "$C_APT" "APT: updating package repositories..."

    apt-get update

    done_msg "$C_APT" "Repositories updated."

    step "$C_APT" "APT: checking available upgrades..."

    UPGRADES="$(apt list --upgradable 2>/dev/null | sed '1d')"

    if [[ -n "$UPGRADES" ]]; then
        echo
        echo "$UPGRADES"
        echo
        echo -e "${C_APT}Installing available system upgrades...${RESET}"
        echo

        apt full-upgrade

        done_msg "$C_APT" "APT packages updated."
    else
        echo
        done_msg "$C_APT" "APT packages are already up to date."
    fi

    [[ -f /var/run/reboot-required ]] && REBOOT_NEEDED=true
fi

###############################################
# DNF
###############################################
if $HAS_DNF; then
    step "$C_DNF" "DNF: updating system packages..."

    dnf upgrade --refresh

    done_msg "$C_DNF" "DNF packages updated."

    # needs-restarting -r exits with 1 when a reboot is required
    rc=0
    dnf needs-restarting -r >/dev/null 2>&1 || rc=$?
    [[ "$rc" -eq 1 ]] && REBOOT_NEEDED=true
fi

###############################################
# Pacman
###############################################
if $HAS_PACMAN; then
    step "$C_PACMAN" "Pacman: updating system packages..."

    pacman -Syu

    done_msg "$C_PACMAN" "Pacman packages updated."

    # Running kernel modules missing => kernel was upgraded
    [[ -d "/usr/lib/modules/$(uname -r)" ]] || REBOOT_NEEDED=true
fi

###############################################
# Snap
###############################################
if $HAS_SNAP; then
    step "$C_SNAP" "Snap: updating packages..."

    snap refresh

    done_msg "$C_SNAP" "Snap packages updated."
fi

###############################################
# Flatpak
###############################################
if $HAS_FLATPAK; then
    step "$C_FLATPAK" "Flatpak: updating applications..."

    flatpak update -y

    done_msg "$C_FLATPAK" "Flatpak applications updated."
fi

###############################################
# Distrobox (runs as the invoking user)
###############################################
if $HAS_DISTROBOX; then
    step "$C_DISTROBOX" "Distrobox: updating containers..."

    if [[ -n "${SUDO_USER:-}" && "$SUDO_USER" != "root" ]]; then
        USER_UID="$(id -u "$SUDO_USER")"
        sudo -u "$SUDO_USER" -H \
            env XDG_RUNTIME_DIR="/run/user/${USER_UID}" \
            distrobox upgrade --all
    else
        distrobox upgrade --all
    fi

    done_msg "$C_DISTROBOX" "Distrobox containers updated."
fi

###############################################
# Reboot check
###############################################
if $REBOOT_NEEDED; then
    echo
    echo -e "${YELLOW}${BOLD}⚠ A system reboot is required.${RESET}"
fi

###############################################
# Finished
###############################################
echo
echo -e "${BOLD}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${RESET}"
echo -e "${BOLD}  ✓ System update completed${RESET}"
echo -e "${BOLD}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${RESET}"
echo
EOF
)"

###############################################
# Install system command
###############################################
install -d -m 0755 /usr/local/sbin
write_if_changed /usr/local/sbin/update "$UPDATE_SCRIPT"

chown root:root /usr/local/sbin/update
chmod 755 /usr/local/sbin/update