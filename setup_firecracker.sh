#!/bin/bash

set -e

echo "Firecracker setup..."

# Check KVM
echo "Checking KVM..."
if ! lsmod | grep -q kvm; then
    echo "Error: KVM module not loaded"
    exit 1
fi

if [ ! -w /dev/kvm ]; then
    echo "Warning: /dev/kvm not writable. You may need to run:"
    echo "sudo usermod -a -G kvm \$USER"
    echo "Then log out and log back in"
fi

# Build Firecracker if needed
FIRECRACKER_BIN="./build/cargo_target/x86_64-unknown-linux-musl/debug/firecracker"
if [ ! -x "$FIRECRACKER_BIN" ]; then
    echo "Building Firecracker..."
    ./tools/devtool build
fi

echo "Setup complete"
