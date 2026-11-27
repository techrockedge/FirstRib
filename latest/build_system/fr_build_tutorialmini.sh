#!/bin/bash
# Exemplar: fr_build_tutorialmini.sh single auto-build script
# wiak Copyright 15Aug2023+ Revised: 17Dec2025 Licence: MIT
# version 2.00 -rc1
# You can fetch the latest version of this script using:
# wget -c https://gitlab.com/firstrib/firstrib/-/raw/master/latest/build_system/fr_build_tutorialmini.sh && chmod +x fr_build_tutorialmini.sh
# SIMPLY READ THIS TO HELP UNDERSTAND THE FIRSTRIB DISTRO BUILD PROCESS

# General Build Instructions:
# Create an empty directory at root of partition you want to boot from
# For example: /KLV_myown
# Put a copy of this script inside that directory, make it executable,
# and run it with no arguments in a terminal opened there

# Fetch the build_firstrib_rootfs build parts:
wget -c https://gitlab.com/firstrib/firstrib/-/raw/master/latest/build_system/build_firstrib_rootfs.sh && chmod +x build_firstrib_rootfs.sh

# Void Linux build plugin used during the build (you can add to this plugin for whatever extras you want in your build)
wget -c https://gitlab.com/firstrib/firstrib/-/raw/master/latest/build_system/noX_f_plugs/f_00_Void_tutorialmini.plug

# Download the boot components:
echo "Fetching huge kernel/modules/firmware. Please wait patiently ..."
wget -c https://gitlab.com/firstrib/firstrib/-/raw/master/latest/build_system/huge_kernels/kernel_usrmerge_default/00modules.sfs # modules
wget -c https://gitlab.com/firstrib/firstrib/-/raw/master/latest/build_system/huge_kernels/kernel_usrmerge_default/01firmware.sfs  # firmware
wget -c https://gitlab.com/firstrib/firstrib/-/raw/master/latest/build_system/huge_kernels/kernel_usrmerge_default/vmlinuz  # kernel
wget -c https://gitlab.com/firstrib/firstrib/-/raw/master/latest/build_system/huge_kernels/kernel_usrmerge_default/readme_kernel_version.txt
wget -c https://gitlab.com/firstrib/firstrib/-/raw/master/latest/build_system/initrd-latest.gz -O initrd.gz  # FR skeleton initrd

# Some useful FirstRib utilities in case you want to modify the initrd or the 07firstrib_rootfs
# All these utilities have a --help option
wget -c https://gitlab.com/firstrib/firstrib/-/raw/master/latest/build_system/wd_grubconfig && chmod +x wd_grubconfig  # When run finds correct grub menu stanza for your system
wget -c https://gitlab.com/firstrib/firstrib/-/raw/master/latest/build_system/modify_initrd_gz.sh && chmod +x modify_initrd_gz.sh  # For 'experts' to modify initrd.gz
wget -c https://gitlab.com/firstrib/firstrib/-/raw/master/latest/build_system/mount_chroot.sh && chmod +x mount_chroot.sh  # To enter rootfs in a chroot
wget -c https://gitlab.com/firstrib/firstrib/-/raw/master/latest/build_system/umount_chroot.sh && chmod +x umount_chroot.sh  # to 'clean up mounts used by above mount_chroot.sh'
wget -c https://gitlab.com/firstrib/firstrib/-/raw/master/latest/build_system/mount_chroot_umount.sh && chmod +x mount_chroot_umount.sh  # combined mount and umount chroot...

# Build the root filesystem to firstrib_rootfs directory
# NOTE WELL1: If you have an alternative f_plugin in your bootfrom directory (name must start with f_),
# simply alter below command to use it
./build_firstrib_rootfs.sh void default amd64 f_00_Void_tutorialmini.plug

# Number the rootfs, in layer position you want it, ready for booting
mv firstrib_rootfs 08firstrib_rootfs

# Fetch optional addon layer 12KL...which contains forum utilities like: 
# save2flash; works with command-line-only distros too; you can ignore the yad not installed warning
# You can optionally unsquash any such numbered sfs, which makes it easy to manually modify
wget -c https://gitlab.com/firstrib/firstrib/-/raw/master/latest/build_system/12KL_gtkdialogGTK3filemnt64.sfs

# The only thing now to do is find exact grub stanza for your system
printf "\nThe FR-based tutorialmini frugal install is now complete.
The FR utility wd_grubconfig will now auto-run to provide you
with a grub config stanza to boot this system. You can re-run
wd_grubconfig at any time from your frugal install location.
Press any key followed by Enter to obtain that grub info\n"
read getgrub
./wd_grubconfig
exit 0
