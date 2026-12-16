# Arch Linux Installation

Step-by-step guide to run over SSH from a live ISO.

**Machine:** Intel, 32 GB RAM, 256 GB NVMe (`/dev/nvme0n1`).
**Hostname / user:** `arco` / `fabri`.
**Setup:** LUKS2, LVM, ext4, GRUB, Secure Boot with `sbctl`, TPM2 auto-unlock.
**Packages:** official repositories only, no AUR.
**Kernels:** `linux` and `linux-lts` as a fallback.

## How to use this guide

- Each code block can be pasted as-is into the SSH session; nothing inside needs editing.
- Blocks that ask for input (passwords, confirmations) contain **a single command**, so pasted lines are never swallowed by a prompt. Run those on their own and answer the prompt.
- Comments live in the text above each block, not inside it.
- If the SSH session drops, reconnect and re-enter the chroot (step 4.3) before continuing.

## Contents

1. [Live ISO preparation](#1-live-iso-preparation)
2. [Partitioning](#2-partitioning)
3. [LUKS, LVM, and filesystems](#3-luks-lvm-and-filesystems)
4. [Base system and packages](#4-base-system-and-packages)
5. [Time, locale, keyboard, and hostname](#5-time-locale-keyboard-and-hostname)
6. [Services and zram](#6-services-and-zram)
7. [Initramfs](#7-initramfs)
8. [GRUB](#8-grub)
9. [Users](#9-users)
10. [Secure Boot keys](#10-secure-boot-keys)
11. [Exit and reboot](#11-exit-and-reboot)
12. [TPM2 enrollment](#12-tpm2-enrollment)
13. [Maintenance notes](#13-maintenance-notes)

---

## 1. Live ISO preparation

### 1.1 On the live ISO console

Set the Italian keyboard layout:

```bash
loadkeys it
```

Verify that the ISO booted in UEFI mode (the directory must exist and list files):

```bash
ls /sys/firmware/efi/efivars
```

### 1.2 Enable SSH

Set a password for the live environment only (interactive):

```bash
passwd
```

Start SSH and show the IP address:

```bash
systemctl start sshd.service
ip -br a
```

**From here on, work over SSH** as `root@<ip>`.

### 1.3 Clock, pacman, and mirrors

Sync the clock, enable parallel downloads and colors, then refresh the mirror list:

```bash
timedatectl set-ntp true
sed -i 's/^#ParallelDownloads.*/ParallelDownloads = 5/; s/^#Color/Color/' /etc/pacman.conf
reflector --country Italy,Germany,France --protocol https --latest 10 --sort rate --save /etc/pacman.d/mirrorlist
```

## 2. Partitioning

> **Caution:** this erases the whole disk. Check the target device before proceeding.

Inspect the disks and confirm that `/dev/nvme0n1` is the 256 GB drive:

```bash
lsblk
```

Create a new GPT table with a 1 GiB EFI partition and a second partition using all the remaining space:

```bash
sfdisk /dev/nvme0n1 << 'END'
label: gpt
size=1GiB, type=U
type=L
END
```

| Partition        | Size            | Type             |
|------------------|----------------:|------------------|
| `/dev/nvme0n1p1` | 1 GiB           | EFI System       |
| `/dev/nvme0n1p2` | Remaining space | Linux filesystem |

Verify the result:

```bash
lsblk /dev/nvme0n1
```

## 3. LUKS, LVM, and filesystems

### 3.1 LUKS2 encryption

LUKS takes the whole second partition (100% of the remaining disk). Format it: type `YES` in capitals and choose a passphrase (interactive):

```bash
cryptsetup -y -v luksFormat /dev/nvme0n1p2
```

Open it as `luks` (interactive, asks for the passphrase):

```bash
cryptsetup open /dev/nvme0n1p2 luks
```

> **Optional TRIM:** to enable TRIM through LUKS, open with `cryptsetup open --allow-discards /dev/nvme0n1p2 luks` and add `,discard` to `rd.luks.options` in step 8.3. This slightly reduces privacy.

### 3.2 LVM

Create the `main` volume group with `home` (100 GiB) and `root` using 100% of the remaining space:

```bash
pvcreate /dev/mapper/luks
vgcreate main /dev/mapper/luks
lvcreate -L 100G main -n home
lvcreate -l 100%FREE main -n root
```

### 3.3 Filesystems and mounts

Create the filesystems:

```bash
mkfs.ext4 /dev/mapper/main-home
mkfs.ext4 /dev/mapper/main-root
mkfs.fat -F32 /dev/nvme0n1p1
```

Mount everything under `/mnt`. `fmask`/`dmask` keep the EFI partition from being readable by everyone:

```bash
mount -o noatime /dev/mapper/main-root /mnt
mount --mkdir -o noatime /dev/mapper/main-home /mnt/home
mount --mkdir -o fmask=0077,dmask=0077 /dev/nvme0n1p1 /mnt/boot
```

Check the layout:

```bash
lsblk /dev/nvme0n1
```

## 4. Base system and packages

### 4.1 Install

Install the base system and all required packages in a single run (interactive: may ask for confirmation):

```bash
pacstrap -K /mnt base base-devel linux linux-lts linux-firmware sof-firmware intel-ucode nano man-db man-pages bash-completion lvm2 cryptsetup grub sbctl efibootmgr networkmanager xdg-user-dirs git openssh plymouth apparmor fwupd exfatprogs zram-generator reflector pacman-contrib tpm2-tools
```

### 4.2 fstab and pacman options

Generate `fstab` and check it:

```bash
genfstab -U /mnt >> /mnt/etc/fstab
cat /mnt/etc/fstab
```

The installed system has its own `pacman.conf`, so set the same options there:

```bash
sed -i 's/^#ParallelDownloads.*/ParallelDownloads = 5/; s/^#Color/Color/' /mnt/etc/pacman.conf
```

### 4.3 Enter the system

```bash
arch-chroot /mnt /bin/bash
```

Initialize and populate the installed system's pacman keyring before installing additional packages. `pacstrap -K` gives the target its own keyring, separate from the live ISO:

```bash
pacman-key --init
pacman-key --populate archlinux
```

**All following steps (5 to 10) run inside the chroot.**

## 5. Time, locale, keyboard, and hostname

Set the time zone and sync the hardware clock:

```bash
ln -sf /usr/share/zoneinfo/Europe/Rome /etc/localtime
hwclock --systohc
```

Enable the `en_US` and `it_IT` locales and set the system language:

```bash
sed -i '/^#\(en_US\|it_IT\)\.UTF-8 UTF-8/s/^#//' /etc/locale.gen
locale-gen
echo "LANG=en_US.UTF-8" > /etc/locale.conf
```

Set the console keyboard layout and the hostname:

```bash
echo "KEYMAP=it" > /etc/vconsole.conf
echo "arco" > /etc/hostname
```

Set `/etc/hosts`:

```bash
tee /etc/hosts << 'END'
127.0.0.1   localhost
::1         localhost
127.0.1.1   arco.localdomain    arco
END
```

## 6. Services and zram

Enable the services (`systemd-timesyncd` keeps the clock in sync):

```bash
systemctl enable NetworkManager sshd apparmor fstrim.timer systemd-timesyncd
```

Configure zram (half of the RAM, capped at 8 GiB, so 8 GiB with 32 GB of RAM):

```bash
tee /etc/systemd/zram-generator.conf << 'END'
[zram0]
zram-size = min(ram / 2, 8192)
compression-algorithm = zstd
END
```

## 7. Initramfs

The systemd-based hooks are required for TPM2 unlocking. `plymouth` must come before `sd-encrypt` so the splash screen is shown at the LUKS prompt.

Set the hooks and check them:

```bash
sed -i 's/^HOOKS=.*/HOOKS=(base systemd autodetect microcode modconf kms keyboard sd-vconsole plymouth block sd-encrypt lvm2 filesystems fsck)/' /etc/mkinitcpio.conf
grep ^HOOKS /etc/mkinitcpio.conf
```

Build the initramfs for both kernels (`linux` and `linux-lts`):

```bash
mkinitcpio -P
```

## 8. GRUB

### 8.1 Install GRUB

The `part_gpt` module is embedded because GRUB cannot load modules with Secure Boot enabled:

```bash
grub-install --target=x86_64-efi --efi-directory=/boot --bootloader-id=GRUB --modules="tpm part_gpt" --disable-shim-lock
```

### 8.2 Configure GRUB

Rewrite `/etc/default/grub` in one go instead of editing it line by line. It shows the menu for 3 seconds, keeps both kernels as top-level entries, boots `linux` by default regardless of entry order, and sets the LUKS device, TPM2 auto-unlock, root volume, and security modules. The LUKS UUID is read automatically:

```bash
LUKS_UUID=$(blkid -s UUID -o value /dev/nvme0n1p2)
tee /etc/default/grub << END
GRUB_DEFAULT="Arch Linux, with Linux linux"
GRUB_TIMEOUT=3
GRUB_TIMEOUT_STYLE=menu
GRUB_DISTRIBUTOR="Arch"
GRUB_DISABLE_SUBMENU=y
GRUB_CMDLINE_LINUX_DEFAULT="loglevel=3 splash"
GRUB_CMDLINE_LINUX="rd.luks.name=${LUKS_UUID}=luks rd.luks.options=tpm2-device=auto root=/dev/mapper/main-root lsm=landlock,lockdown,yama,integrity,apparmor,bpf"
END
```

Check that the UUID was filled in:

```bash
grep ^GRUB_CMDLINE_LINUX= /etc/default/grub
```

### 8.3 Generate the configuration

```bash
grub-mkconfig -o /boot/grub/grub.cfg
```

## 9. Users

Create the `fabri` user:

```bash
useradd -m -G wheel -s /bin/bash fabri
```

Set its password (interactive):

```bash
passwd fabri
```

Enable `sudo` for the `wheel` group (created with the right permissions from the start) and validate the syntax:

```bash
echo '%wheel ALL=(ALL:ALL) ALL' | install -m 0440 /dev/stdin /etc/sudoers.d/10-wheel
visudo -c
```

Lock the root account (the password set in step 1.2 was for the live ISO only):

```bash
passwd -l root
```

## 10. Secure Boot keys

> **Warning:** before proceeding, reset the Secure Boot keys in the BIOS (Setup Mode) and clear the TPM.

Check the status (it must report Setup Mode enabled), create the keys, and enroll them. `-m` also enrolls the Microsoft keys, required for firmware option ROMs:

```bash
sbctl status
sbctl create-keys
sbctl enroll-keys -m
```

Sign the kernels, GRUB and its EFI helper images, and fwupd, then verify:

```bash
sbctl sign -s /boot/vmlinuz-linux
sbctl sign -s /boot/vmlinuz-linux-lts
sbctl sign -s /boot/EFI/GRUB/grubx64.efi
sbctl sign -s /boot/grub/x86_64-efi/core.efi
sbctl sign -s /boot/grub/x86_64-efi/grub.efi
sbctl sign -s /usr/lib/fwupd/efi/fwupdx64.efi -o /usr/lib/fwupd/efi/fwupdx64.efi.signed
sbctl verify
```

If key enrollment fails with `File is immutable`, run `chattr -i` on each efivars file listed in the error (replace `<file>`):

```bash
chattr -i <file>
```

## 11. Exit and reboot

Leave the chroot, unmount, and reboot:

```bash
exit
umount -R /mnt
reboot
```

Before booting, make sure Secure Boot is **enabled** in the BIOS. The LUKS passphrase is requested on the first boot.

## 12. TPM2 enrollment

After the first boot, log in as `fabri` and open a root shell:

```bash
sudo -i
```

Verify Secure Boot (expected: `enabled (user)`):

```bash
bootctl status | grep -i "secure boot"
```

### 12.1 Recovery key

Generate a recovery key (interactive: asks for the LUKS passphrase):

```bash
systemd-cryptenroll /dev/nvme0n1p2 --recovery-key
```

**Save the key somewhere safe, not on this disk** (password manager or another machine).

### 12.2 TPM2 unlock

Enroll TPM2 unlocking bound to PCR 7 (the Secure Boot state). Interactive: asks for the passphrase:

```bash
systemd-cryptenroll /dev/nvme0n1p2 --wipe-slot=tpm2 --tpm2-device=auto --tpm2-pcrs=7
```

**Optional, instead of the command above:** also require a PIN, to protect the disk if the laptop is stolen:

```bash
systemd-cryptenroll /dev/nvme0n1p2 --wipe-slot=tpm2 --tpm2-device=auto --tpm2-pcrs=7 --tpm2-with-pin=yes
```

### 12.3 Test

```bash
reboot
```

If automatic unlock fails after a firmware update or a Secure Boot key change, unlock with the passphrase or recovery key and repeat step 12.2.

## 13. Maintenance notes

`sbctl` installs hooks that automatically re-sign tracked EFI files after kernel and bootloader package updates. GRUB still needs its EFI image rebuilt after a `grub` package update. Install a pacman hook once to do that automatically; it checks that `/boot` is mounted as the EFI partition before writing to it:

```bash
install -d -m 0755 /usr/local/libexec /etc/pacman.d/hooks
tee /usr/local/libexec/reinstall-grub-secureboot <<'END'
#!/usr/bin/bash
set -euo pipefail

if ! /usr/bin/mountpoint -q /boot; then
    echo "ERROR: /boot is not mounted; refusing to reinstall GRUB." >&2
    exit 1
fi

if [[ "$(/usr/bin/findmnt -n -o FSTYPE --target /boot)" != "vfat" ]]; then
    echo "ERROR: /boot is not a vfat EFI partition; refusing to reinstall GRUB." >&2
    exit 1
fi

/usr/bin/grub-install --target=x86_64-efi --efi-directory=/boot --bootloader-id=GRUB --modules="tpm part_gpt" --disable-shim-lock --no-nvram
/usr/bin/sbctl sign-all
END
chmod 0755 /usr/local/libexec/reinstall-grub-secureboot

tee /etc/pacman.d/hooks/zzzz-reinstall-grub.hook <<'END'
[Trigger]
Operation = Upgrade
Type = Package
Target = grub

[Action]
Description = Reinstalling and signing GRUB after update
When = PostTransaction
Exec = /usr/local/libexec/reinstall-grub-secureboot
END
```
