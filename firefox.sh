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

        if [[ "${ID:-}" == "ubuntu" ]] && command -v snap >/dev/null 2>&1; then
            if snap list firefox >/dev/null 2>&1; then
                echo "Firefox Snap is already installed."
            else
                snap install firefox
            fi
            exit 0
        fi

        MOZILLA_KEY="/etc/apt/keyrings/packages.mozilla.org.asc"
        install -d -m 0755 /etc/apt/keyrings

        TMP_MOZILLA_KEY="$(mktemp)"
        trap 'rm -f "$TMP_MOZILLA_KEY"' EXIT

        curl -fsSL \
            https://packages.mozilla.org/apt/repo-signing-key.gpg \
            -o "$TMP_MOZILLA_KEY"
        if [[ ! -f "$MOZILLA_KEY" ]] || ! cmp -s "$TMP_MOZILLA_KEY" "$MOZILLA_KEY"; then
            install -m 0644 "$TMP_MOZILLA_KEY" "$MOZILLA_KEY"
        fi

        write_if_changed /etc/apt/sources.list.d/mozilla.sources "$(cat <<'EOF'
Types: deb
URIs: https://packages.mozilla.org/apt
Suites: mozilla
Components: main
Architectures: amd64
Signed-By: /etc/apt/keyrings/packages.mozilla.org.asc
EOF
)"

        if [[ "${ID:-}" == "ubuntu" ]]; then
            write_if_changed /etc/apt/preferences.d/mozilla "$(cat <<'EOF'
Package: *
Pin: origin packages.mozilla.org
Pin-Priority: 1000
EOF
)"
        fi

        apt-get update
        apt-get install -y firefox
        ;;

    dnf)
        if ! command -v dnf >/dev/null 2>&1; then
            echo "ERROR: dnf is not available on this system." >&2
            exit 1
        fi

        if ! rpm -q firefox &>/dev/null; then
            dnf install -y firefox
        else
            echo "Package already installed: firefox"
        fi
        ;;
    pacman)
        if ! pacman -Q firefox >/dev/null 2>&1; then
            pacman -S --needed --noconfirm firefox
        else
            echo "Package already installed: firefox"
        fi
        ;;
esac

echo "Firefox installation completed using $PACKAGE_MANAGER."
