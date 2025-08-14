#!/bin/bash

VM_IP="172.16.0.2"
SSH_KEY="ubuntu-24.04.id_rsa"

if ! ping -c 1 -W 2 $VM_IP &>/dev/null; then
    echo "VM not reachable. Start VM with: ./firecracker-vm.sh start"
    exit 1
fi

echo "Transferring install script..."
scp -i $SSH_KEY -o StrictHostKeyChecking=no install.sh root@$VM_IP:/root/install.sh

if [ $? -eq 0 ]; then
    echo "Script transferred. SSH and run: chmod +x install.sh && ./install.sh"
else
    echo "Transfer failed"
    exit 1
fi
