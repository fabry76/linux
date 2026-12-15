#!/usr/bin/env bash
set -euo pipefail

CONTAINER_NAME="debian"

distrobox create \
    --yes \
    --name "$CONTAINER_NAME" \
    --image debian:latest \
    --hostname "$(uname -n)" \
    --additional-packages "ca-certificates curl debconf-utils desktop-file-utils fastfetch git gnupg locales nano starship build-essential"

ROOT_COMMAND=$(cat <<'ROOT_SCRIPT'
set -euo pipefail

write_if_changed() {
    local file="$1"
    local content="$2"

    if [ -f "$file" ] && printf '%s\n' "$content" | cmp -s - "$file"; then
        return 0
    fi

    printf '%s\n' "$content" > "$file"
}

install -d -m 0755 /etc/apt/keyrings /etc/apt/sources.list.d

tmp_key="$(mktemp)"
trap 'rm -f "$tmp_key"' EXIT

curl -fsSL https://packages.microsoft.com/keys/microsoft.asc |
    gpg --batch --yes --dearmor --output "$tmp_key"

install -m 0644 "$tmp_key" /etc/apt/keyrings/microsoft-vscode.gpg

architecture="$(dpkg --print-architecture)"
write_if_changed /etc/apt/sources.list.d/vscode.sources "$(cat <<SOURCE
Types: deb
URIs: https://packages.microsoft.com/repos/code
Suites: stable
Components: main
Architectures: $architecture
Signed-By: /etc/apt/keyrings/microsoft-vscode.gpg
SOURCE
)"

echo "code code/add-microsoft-repo boolean false" | debconf-set-selections

apt-get update
DEBIAN_FRONTEND=noninteractive apt-get install -y code

for loc in en_US.UTF-8 it_IT.UTF-8; do
    if grep -qE "^#[[:space:]]*${loc} UTF-8$" /etc/locale.gen; then
        sed -i -E "s/^#[[:space:]]*(${loc} UTF-8)$/\1/" /etc/locale.gen
    elif ! grep -qE "^${loc} UTF-8$" /etc/locale.gen; then
        echo "${loc} UTF-8" >> /etc/locale.gen
    fi
done
locale-gen
ROOT_SCRIPT
)

distrobox enter --name "$CONTAINER_NAME" -- sudo bash -lc "$ROOT_COMMAND"
distrobox enter --name "$CONTAINER_NAME" -- distrobox-export --app code