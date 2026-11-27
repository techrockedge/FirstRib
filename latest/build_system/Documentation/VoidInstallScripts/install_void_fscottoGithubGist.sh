#!/usr/bin/env bash

# Exit immediately if a command exits with a non-zero status.
set -e

# === CONFIGURATION ===
# Define disk and partition paths
DISK="/dev/nvme0n1"
EFI_PARTITION="${DISK}p1"
BOOT_PARTITION="${DISK}p2"
LUKS_PARTITION="${DISK}p3"

# System and user specific settings
HOSTNAME="nymph"
USERNAME="fscotto"
USER_SHELL="/bin/zsh"
TIMEZONE="Europe/Rome"

# LVM logical volume sizes
ROOT_PERC="30%VG"   # 30% of Volume Group for root
HOME_PERC="100%FREE" # All remaining free space for home

# Cryptsetup and LVM names
CRYPT_NAME="cryptroot"
VG_NAME="vg_nymph"

# Partition sizes
BOOT_SIZE="+1024M" # 1024 MB for /boot
EFI_SIZE="+512M"   # 512 MB for EFI System Partition

# === INSTALL PREREQUISITES ===
echo ">> Installing gptfdisk on the live system..."
# Install necessary tools on the live environment
xbps-install -Syu xbps gptfdisk parted xtools
clear

# === PARTITIONING (GPT) ===
echo ">> Partitioning disk $DISK..."
# Clear existing partition table and create new GPT partitions
sgdisk -Z $DISK # Zap all GPT data structures and clear MBR
sgdisk -n1:1M:${EFI_SIZE} -t1:EF00 -c1:"EFI System" $DISK # EFI System Partition (512MB)
sgdisk -n2:0:${BOOT_SIZE} -t2:8300 -c2:"Boot" $DISK       # Boot partition (1024MB)
sgdisk -n3:0:0 -t3:8300 -c3:"LUKS" $DISK                 # LUKS encrypted partition (rest of the disk)
partprobe $DISK # Inform the OS about partition table changes

# === FILESYSTEM CREATION ===
echo ">> Formatting EFI partition..."
# Format EFI partition as FAT32
mkfs.vfat -F32 ${EFI_PARTITION}
echo ">> Formatting /boot..."
# Format boot partition as ext4
mkfs.ext4 ${BOOT_PARTITION}

# === LUKS ENCRYPTION + LVM SETUP ===
echo ">> Creating LUKS encrypted container on ${LUKS_PARTITION}..."
# Format the LUKS partition with LUKS2. This will prompt for a passphrase.
# The user will need to enter this passphrase at boot.
cryptsetup luksFormat --type luks2 ${LUKS_PARTITION}
# Open the LUKS container
cryptsetup luksOpen ${LUKS_PARTITION} $CRYPT_NAME

echo ">> Creating LVM volumes..."
# Create Physical Volume on the opened LUKS container
pvcreate /dev/mapper/$CRYPT_NAME
# Create Volume Group
vgcreate $VG_NAME /dev/mapper/$CRYPT_NAME
# Create Logical Volumes for root and home
lvcreate -l $ROOT_PERC -n lv_root $VG_NAME
lvcreate -l $HOME_PERC -n lv_home $VG_NAME

echo ">> Formatting LVM volumes..."
# Format the LVM logical volumes as ext4
mkfs.ext4 /dev/$VG_NAME/lv_root
mkfs.ext4 /dev/$VG_NAME/lv_home

# === MOUNT TARGET FILESYSTEMS ===
echo ">> Mounting target root..."
# Mount the root logical volume
mount /dev/$VG_NAME/lv_root /mnt

# Create and mount home directory
mkdir -p /mnt/home
mount /dev/$VG_NAME/lv_home /mnt/home

# Create and mount boot partition
mkdir -p /mnt/boot
mount ${BOOT_PARTITION} /mnt/boot

# Create and mount EFI System Partition
mkdir -p /mnt/boot/efi
mount ${EFI_PARTITION} /mnt/boot/efi

# === INSTALL VOID BASE SYSTEM ===
# Copy XBPS keys for package verification
mkdir -p /mnt/var/db/xbps/keys
cp /var/db/xbps/keys/* /mnt/var/db/xbps/keys/

echo ">> Installing base system..."
# Install base system and necessary packages into the mounted root
xbps-install -Sy -R https://repo-default.voidlinux.org/current -r /mnt base-system grub-x86_64-efi cryptsetup lvm2 dracut NetworkManager git zsh xtools 

# === FILESYSTEM CONFIGURATION ===
echo ">> Generating /etc/fstab for new installation"
# Generate fstab for the new system
xgenfstab /mnt > /mnt/etc/fstab

# === CHROOT CONFIGURATION ===
# Create a post-installation script to be run inside the chroot environment
cat > /mnt/post_install.sh << EOF
#!/usr/bin/env bash

set -e

# Set root directory permissions
chown root:root /
chmod 755 /

echo ">> Setting root password..."
passwd root # Prompt for root password

echo ">> Creating user: ${USERNAME}"
# Add new user with specified shell and groups
useradd -m -G wheel,network,video,audio,cdrom,dialout,storage,scanner,plugdev -s ${USER_SHELL} ${USERNAME}
passwd ${USERNAME} # Prompt for user password

echo ">> Setting hostname..."
echo "${HOSTNAME}" > /etc/hostname # Set the system hostname

echo ">> Enable wheel group for sudoers"
# Open visudo to uncomment the wheel group line (manual step for the user inside chroot)
visudo

# Configure system locale
echo "LANG=en_US.UTF-8" > /etc/locale.conf
echo "en_US.UTF-8 UTF-8" >> /etc/default/libc-locales
ln -sf /usr/share/zoneinfo/$TIMEZONE /etc/localtime # Set timezone
xbps-reconfigure -f glibc-locales # Reconfigure glibc locales

# === CONFIGURE GRUB ===
echo ">> Configuring GRUB..."
# Get UUID of the LUKS partition
CRYPT_UUID="$(blkid -s UUID -o value ${LUKS_PARTITION})"
GRUB_FILE="/etc/default/grub"

# Update or create GRUB_CMDLINE_LINUX to include LVM and LUKS UUID for initramfs
CMDLINE_STRING="rd.lvm.vg=${VG_NAME} rd.luks.uuid=\${CRYPT_UUID}"
if grep -q '^GRUB_CMDLINE_LINUX=' "\${GRUB_FILE}"; then
    sed -i "s|^GRUB_CMDLINE_LINUX=.*|GRUB_CMDLINE_LINUX=\"\${CMDLINE_STRING}\"|" "\${GRUB_FILE}"
else
    echo "GRUB_CMDLINE_LINUX=\"\${CMDLINE_STRING}\"" >> "\${GRUB_FILE}"
fi

# Add GRUB_ENABLE_CRYPTODISK to enable cryptodevice support in GRUB
if ! grep -q '^GRUB_ENABLE_CRYPTODISK=' "\${GRUB_FILE}"; then
    echo "GRUB_ENABLE_CRYPTODISK=y" >> "\${GRUB_FILE}"
fi

# === LUKS CONFIGURATION FOR BOOT ===
# --- IMPORTANT CHANGE: Removed volume.key for manual passphrase entry ---
# No volume.key generation or addition. The user will be prompted for passphrase.

# Configure /etc/crypttab for LUKS volume
# 'none' indicates that no keyfile is used, prompting for passphrase.
echo "${CRYPT_NAME} UUID=\${CRYPT_UUID} none luks" > /etc/crypttab

# Configure Dracut to include necessary components in the initramfs
mkdir -p /etc/dracut.conf.d/
# Dracut needs /etc/crypttab to know about the encrypted volume
echo "install_items+=\" /etc/crypttab \"" > /etc/dracut.conf.d/10-crypt.conf
echo "hostonly=yes" >> /etc/dracut.conf.d/10-crypt.conf # Optimize initramfs size

# === INSTALL BOOTLOADER ===
# Install GRUB to the EFI partition
grub-install --target=x86_64-efi --efi-directory=/boot/efi --bootloader-id="Void"
# Reconfigure all packages to ensure proper setup (including dracut for initramfs)
xbps-reconfigure -fa

# === USER CUSTOMIZATION ===
echo ">> Fix network parameters"
mkdir -p /etc/NetworkManager/conf.d/
echo "[main]" >> /etc/NetworkManager/conf.d/dns-config.conf
echo "plugins=ifupdown,keyfile" >> /etc/NetworkManager/conf.d/dns-config.conf
echo "dns=default" >> /etc/NetworkManager/conf.d/dns-config.conf
echo "rc-manager=symlink" >> /etc/NetworkManager/conf.d/dns-config.conf

echo "# Disable IPv6 for all interfaces"
echo "net.ipv6.conf.all.disable_ipv6 = 1" >> /etc/sysctl.conf
echo "net.ipv6.conf.default.disable_ipv6 = 1" >> /etc/sysctl.conf
echo "net.ipv6.conf.lo.disable_ipv6 = 1" >> /etc/sysctl.conf

rm /etc/resolv.conf

echo ">> Setting up runit per-user supervision for ${USERNAME}..."

USER_RUNIT_DIR="/home/${USERNAME}/.local/runit"

# Make directory tree for user services
mkdir -p "\${USER_RUNIT_DIR}"
install -d -o ${USERNAME} -g ${USERNAME} "\${USER_RUNIT_DIR}/sv"
install -d -o ${USERNAME} -g ${USERNAME} "\${USER_RUNIT_DIR}/service"

chown -R ${USERNAME}:${USERNAME} "\${USER_RUNIT_DIR}"

# Create start service for user
echo "#!/bin/sh" >> "\${USER_RUNIT_DIR}/start"
echo "exec runsvdir -P \"\$HOME/.local/runit/service\"" >> "\${USER_RUNIT_DIR}/start"

chmod +x "\${USER_RUNIT_DIR}/start"
chown ${USERNAME}:${USERNAME} "\${USER_RUNIT_DIR}/start"

EOF

# Make the post-install script executable
chmod +x /mnt/post_install.sh
# Execute the post-install script inside the chroot
xchroot /mnt /post_install.sh
# Remove the temporary post-install script
rm /mnt/post_install.sh

# Unmount all mounted filesystems after chroot operations are complete
umount -R /mnt

echo ">> Installation completed. Now reboot your system."

