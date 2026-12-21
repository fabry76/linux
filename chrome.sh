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

write_if_changed() {
    local file="$1"
    local content="$2"

    if [[ -f "$file" ]] && printf "%s" "$content" | cmp -s - "$file"; then
        return 0
    fi

    printf "%s" "$content" > "$file"
}

INSTALL_SKIPPED=false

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

case "$PACKAGE_MANAGER" in
    apt)
        if ! command -v apt-get >/dev/null 2>&1; then
            echo "ERROR: apt-get is not available on this system." >&2
            exit 1
        fi

        CHROME_KEY="/etc/apt/keyrings/google-chrome.asc"
        install -d -m 0755 /etc/apt/keyrings

        TMP_CHROME_KEY="$(mktemp)"
        trap 'rm -f "$TMP_CHROME_KEY"' EXIT

        curl -fsSL \
            https://dl.google.com/linux/linux_signing_key.pub \
            -o "$TMP_CHROME_KEY"
        if [[ ! -f "$CHROME_KEY" ]] || ! cmp -s "$TMP_CHROME_KEY" "$CHROME_KEY"; then
            install -m 0644 "$TMP_CHROME_KEY" "$CHROME_KEY"
        fi

        write_if_changed /etc/apt/sources.list.d/google-chrome.sources "$(cat <<'EOF'
Types: deb
URIs: https://dl.google.com/linux/chrome/deb/
Suites: stable
Components: main
Architectures: amd64
Signed-By: /etc/apt/keyrings/google-chrome.asc
EOF
)"

        # Prevent the package from adding its own repository and keyring.
        [[ -e /etc/default/google-chrome ]] || touch /etc/default/google-chrome

        apt-get update
        apt-get install -y google-chrome-stable
        ;;

    dnf)
        if ! command -v dnf >/dev/null 2>&1; then
            echo "ERROR: dnf is not available on this system." >&2
            exit 1
        fi

        dnf config-manager setopt google-chrome.enabled=1

        if ! rpm -q google-chrome-stable &>/dev/null; then
            dnf install -y google-chrome-stable
        else
            echo "Package already installed: google-chrome-stable"
        fi
        ;;
    pacman)
        echo "Google Chrome is not available through Arch repositories."
        echo "Skipping Google Chrome installation on Arch."
        INSTALL_SKIPPED=true
        ;;
esac

if [[ "$INSTALL_SKIPPED" == false ]]; then
    echo "Chrome installation completed using $PACKAGE_MANAGER."
fi
