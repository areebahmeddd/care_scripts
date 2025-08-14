#!/bin/bash

echo "Downloading Ubuntu images..."

ARCH="$(uname -m)"
release_url="https://github.com/firecracker-microvm/firecracker/releases"
latest_version=$(basename $(curl -fsSLI -o /dev/null -w %{url_effective} ${release_url}/latest))
CI_VERSION=${latest_version%.*}

# Download kernel
echo "Downloading kernel..."
latest_kernel_key=$(curl -s "http://spec.ccfc.min.s3.amazonaws.com/?prefix=firecracker-ci/$CI_VERSION/$ARCH/vmlinux-&list-type=2" \
    | grep -oP "(?<=<Key>)(firecracker-ci/$CI_VERSION/$ARCH/vmlinux-[0-9]+\.[0-9]+\.[0-9]{1,3})(?=</Key>)" \
    | sort -V | tail -1)

if [ -n "$latest_kernel_key" ]; then
    kernel_file=$(basename "$latest_kernel_key")
    if [ ! -f "$kernel_file" ]; then
        echo "Downloading: $kernel_file"
        wget -q "https://s3.amazonaws.com/spec.ccfc.min/${latest_kernel_key}" -O "$kernel_file"
        echo "Kernel downloaded"
    else
        echo "Kernel already exists"
    fi
else
    echo "Error: Could not find kernel image"
    exit 1
fi

# Download Ubuntu rootfs
echo "Downloading Ubuntu rootfs..."
latest_ubuntu_key=$(curl -s "http://spec.ccfc.min.s3.amazonaws.com/?prefix=firecracker-ci/$CI_VERSION/$ARCH/ubuntu-&list-type=2" \
    | grep -oP "(?<=<Key>)(firecracker-ci/$CI_VERSION/$ARCH/ubuntu-[0-9]+\.[0-9]+\.squashfs)(?=</Key>)" \
    | sort -V | tail -1)

if [ -n "$latest_ubuntu_key" ]; then
    ubuntu_file=$(basename "$latest_ubuntu_key")
    ubuntu_version=$(basename $latest_ubuntu_key .squashfs | grep -oE '[0-9]+\.[0-9]+')
    
    if [ ! -f "ubuntu-$ubuntu_version.squashfs.upstream" ]; then
        echo "Downloading: ubuntu-$ubuntu_version"
        wget -q -O "ubuntu-$ubuntu_version.squashfs.upstream" "https://s3.amazonaws.com/spec.ccfc.min/$latest_ubuntu_key"
        echo "Ubuntu rootfs downloaded"
    else
        echo "Ubuntu rootfs already exists"
    fi
else
    echo "Error: Could not find Ubuntu rootfs"
    exit 1
fi

# Create SSH-enabled rootfs
echo "Creating SSH-enabled rootfs..."

if [ ! -f "ubuntu-$ubuntu_version.ext4" ]; then
    echo "Extracting squashfs..."
    if command -v unsquashfs >/dev/null 2>&1; then
        rm -rf squashfs-root
        unsquashfs "ubuntu-$ubuntu_version.squashfs.upstream"
        
        # Create SSH key if it doesn't exist
        if [ ! -f "ubuntu-$ubuntu_version.id_rsa" ]; then
            ssh-keygen -f "ubuntu-$ubuntu_version.id_rsa" -N "" -q
            echo "SSH key created"
        fi
        
        # Set up authorized keys
        mkdir -p squashfs-root/root/.ssh
        cp "ubuntu-$ubuntu_version.id_rsa.pub" squashfs-root/root/.ssh/authorized_keys
        chmod 600 squashfs-root/root/.ssh/authorized_keys
        chmod 700 squashfs-root/root/.ssh
        
        echo "Creating ext4 filesystem..."
        sudo chown -R root:root squashfs-root
        truncate -s 30G "ubuntu-$ubuntu_version.ext4"
        sudo mkfs.ext4 -d squashfs-root -F "ubuntu-$ubuntu_version.ext4"
        
        echo "SSH-enabled rootfs created"
        
        # Cleanup
        sudo rm -rf squashfs-root
    else
        echo "Error: unsquashfs not found. Installing squashfs-tools..."
        sudo apt update && sudo apt install -y squashfs-tools
        echo "Please run this script again"
        exit 1
    fi
else
    echo "SSH-enabled rootfs already exists"
fi

echo "Download complete"
