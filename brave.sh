#!/usr/bin/env bash
set -euo pipefail

if [[ "$EUID" -ne 0 ]]; then
    echo "ERROR: This script must be run as root (sudo)." >&2
    exit 1
fi

if [[ ! -r /etc/os-release ]]; then
    echo "ERROR: Cannot identify the distribution: /etc/os-release is unavailable." >&2
    exit 1
fi

. /etc/os-release

case " ${ID:-} ${ID_LIKE:-} " in
    *" debian "*|*" ubuntu "*)
        PACKAGE_MANAGER="apt"
        ;;
    *" fedora "*|*" rhel "*|*" centos "*|*" rocky "*|*" almalinux "*)
        PACKAGE_MANAGER="dnf"
        ;;
    *" arch "*)
        PACKAGE_MANAGER="pacman"
        ;;
    *)
        echo "ERROR: Unsupported distribution: ${ID:-unknown}." >&2
        exit 1
        ;;
esac

write_if_changed() {
    local file="$1"
    local content="$2"

    if [[ -f "$file" ]] && printf "%s" "$content" | cmp -s - "$file"; then
        return 0
    fi

    printf "%s" "$content" > "$file"
}

case "$PACKAGE_MANAGER" in
    apt)
        if ! command -v apt-get >/dev/null 2>&1; then
            echo "ERROR: apt-get is not available on this system." >&2
            exit 1
        fi

        TMP_BRAVE_KEY="$(mktemp)"
        trap 'rm -f "$TMP_BRAVE_KEY"' EXIT

        curl -fsSL \
            https://brave-browser-apt-release.s3.brave.com/brave-browser-archive-keyring.gpg \
            -o "$TMP_BRAVE_KEY"

        install -d -m 0755 /etc/apt/keyrings
        install -m 0644 "$TMP_BRAVE_KEY" \
            /etc/apt/keyrings/brave-browser-archive-keyring.gpg

        write_if_changed /etc/apt/sources.list.d/brave-browser.sources "$(cat <<'EOF'
Types: deb
URIs: https://brave-browser-apt-release.s3.brave.com/
Suites: stable
Components: main
Architectures: amd64
Signed-By: /etc/apt/keyrings/brave-browser-archive-keyring.gpg
EOF
)"

        apt-get update
        apt-get install -y brave-origin
        ;;

    dnf)
        if ! command -v dnf >/dev/null 2>&1; then
            echo "ERROR: dnf is not available on this system." >&2
            exit 1
        fi

        REPO_URL="https://brave-browser-rpm-release.s3.brave.com/brave-browser.repo"
        REPO_ID="brave-browser"
        PKG="brave-origin"

        if ! dnf repolist --enabled | awk '{print $1}' | grep -qx "$REPO_ID"; then
            dnf config-manager addrepo --from-repofile="$REPO_URL"
            dnf makecache --refresh
            echo "Repository added"
        else
            echo "Repository already present"
        fi

        if ! rpm -q "$PKG" &>/dev/null; then
            dnf install -y "$PKG"
        else
            echo "Package already installed: $PKG"
        fi
        ;;
    pacman)
        if command -v flatpak >/dev/null 2>&1; then
            flatpak install -y --noninteractive --system flathub com.brave.Browser
        elif command -v yay >/dev/null 2>&1; then
            yay -S --needed --noconfirm brave-bin
        elif command -v paru >/dev/null 2>&1; then
            paru -S --needed --noconfirm brave-bin
        else
            echo "ERROR: Brave is not available from official Arch repositories; install Flatpak, yay, or paru." >&2
            exit 1
        fi
        ;;
esac

echo "Brave installation completed using $PACKAGE_MANAGER."
