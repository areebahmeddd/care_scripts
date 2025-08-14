#!/bin/bash

FIRECRACKER_BIN="./build/cargo_target/x86_64-unknown-linux-musl/debug/firecracker"
KERNEL="vmlinux-6.1.128"
ROOTFS="ubuntu-24.04.ext4"
SSH_KEY="ubuntu-24.04.id_rsa"
VM_IP="172.16.0.2"

show_usage() {
    echo "Commands:"
    echo "  start    - Start Ubuntu VM"
    echo "  stop     - Stop running VM"
    echo "  status   - Check VM status"
    echo "  setup    - Run initial setup"
    echo ""
}

check_requirements() {
    if [[ ! -f "$FIRECRACKER_BIN" ]]; then
        echo "Firecracker binary not found. Run: $0 setup"
        exit 1
    fi
    
    if [[ ! -f "$KERNEL" ]] || [[ ! -f "$ROOTFS" ]] || [[ ! -f "$SSH_KEY" ]]; then
        echo "VM files missing. Run: $0 setup"
        exit 1
    fi
}

setup_network() {
    sudo ip tuntap add tap0 mode tap 2>/dev/null || true
    sudo ip addr add 172.16.0.1/30 dev tap0 2>/dev/null || true
    sudo ip link set tap0 up 2>/dev/null || true
    
    # Clean up existing rules first
    sudo iptables -t nat -D PREROUTING -p tcp --dport 9000 -j DNAT --to-destination $VM_IP:9000 2>/dev/null || true
    sudo iptables -t nat -D OUTPUT -p tcp --dport 9000 -j DNAT --to-destination $VM_IP:9000 2>/dev/null || true
    sudo iptables -D FORWARD -p tcp -d $VM_IP --dport 9000 -j ACCEPT 2>/dev/null || true
    sudo iptables -t nat -D POSTROUTING -s 172.16.0.0/30 -j MASQUERADE 2>/dev/null || true
    
    # Add fresh rules
    sudo iptables -t nat -A PREROUTING -p tcp --dport 9000 -j DNAT --to-destination $VM_IP:9000
    sudo iptables -t nat -A OUTPUT -p tcp --dport 9000 -j DNAT --to-destination $VM_IP:9000
    sudo iptables -A FORWARD -p tcp -d $VM_IP --dport 9000 -j ACCEPT
    sudo iptables -t nat -A POSTROUTING -s 172.16.0.0/30 -j MASQUERADE
}

start_vm() {
    check_requirements
    setup_network
    
    echo "Starting VM..."
    
    # Clean start
    sudo rm -f /tmp/firecracker.socket 2>/dev/null || true
    
    sudo $FIRECRACKER_BIN --api-sock /tmp/firecracker.socket &
    FC_PID=$!
    sleep 3
    
    # Configure VM
    sudo curl --unix-socket /tmp/firecracker.socket -i \
        -X PUT 'http://localhost/machine-config' \
        -H 'Accept: application/json' \
        -H 'Content-Type: application/json' \
        -d '{"vcpu_count": 2, "mem_size_mib": 4096, "smt": false}'
    
    sudo curl --unix-socket /tmp/firecracker.socket -i \
        -X PUT 'http://localhost/boot-source' \
        -H 'Accept: application/json' \
        -H 'Content-Type: application/json' \
        -d "{\"kernel_image_path\": \"$KERNEL\", \"boot_args\": \"console=ttyS0 reboot=k panic=1 pci=off ip=172.16.0.2::172.16.0.1:255.255.255.252::eth0:off\"}"
    
    sudo curl --unix-socket /tmp/firecracker.socket -i \
        -X PUT 'http://localhost/drives/rootfs' \
        -H 'Accept: application/json' \
        -H 'Content-Type: application/json' \
        -d "{\"drive_id\": \"rootfs\", \"path_on_host\": \"$ROOTFS\", \"is_root_device\": true, \"is_read_only\": false}"
    
    sudo curl --unix-socket /tmp/firecracker.socket -i \
        -X PUT 'http://localhost/network-interfaces/eth0' \
        -H 'Accept: application/json' \
        -H 'Content-Type: application/json' \
        -d '{"iface_id": "eth0", "guest_mac": "AA:FC:00:00:00:01", "host_dev_name": "tap0"}'
    
    # Start VM
    sudo curl --unix-socket /tmp/firecracker.socket -i \
        -X PUT 'http://localhost/actions' \
        -H 'Accept: application/json' \
        -H 'Content-Type: application/json' \
        -d '{"action_type": "InstanceStart"}'
    
    echo "VM started. SSH: ssh -i ubuntu-24.04.id_rsa -o StrictHostKeyChecking=no root@$VM_IP"
}

cleanup_network() {
    sudo iptables -t nat -D PREROUTING -p tcp --dport 9000 -j DNAT --to-destination $VM_IP:9000 2>/dev/null || true
    sudo iptables -t nat -D OUTPUT -p tcp --dport 9000 -j DNAT --to-destination $VM_IP:9000 2>/dev/null || true
    sudo iptables -D FORWARD -p tcp -d $VM_IP --dport 9000 -j ACCEPT 2>/dev/null || true
    sudo iptables -t nat -D POSTROUTING -s 172.16.0.0/30 -j MASQUERADE 2>/dev/null || true
}

stop_vm() {
    echo "Stopping VM..."
    
    sudo curl --unix-socket /tmp/firecracker.socket -i \
        -X PUT 'http://localhost/actions' \
        -H 'Accept: application/json' \
        -H 'Content-Type: application/json' \
        -d '{"action_type": "SendCtrlAltDel"}' 2>/dev/null || true
    
    sleep 3
    
    sudo pkill -f firecracker 2>/dev/null || true
    sudo rm -f /tmp/firecracker.socket 2>/dev/null || true
    cleanup_network
    
    echo "VM stopped"
}

check_status() {
    if pgrep -f firecracker &>/dev/null; then
        echo "Firecracker is running"
        if ping -c 1 -W 2 $VM_IP &>/dev/null; then
            echo "VM is reachable at $VM_IP"
        else
            echo "VM is starting"
        fi
    else
        echo "Firecracker is not running"
    fi
}

run_setup() {
    echo "Running initial setup..."
    
    if [[ -f "setup_firecracker.sh" ]] && [[ -f "download_ubuntu.sh" ]]; then
        ./setup_firecracker.sh
        ./download_ubuntu.sh
        echo "Setup complete"
    else
        echo "Setup scripts not found"
        exit 1
    fi
}

# Main command handling
case "${1:-}" in
    start)
        start_vm
        ;;
    stop)
        stop_vm
        ;;
    status)
        check_status
        ;;
    setup)
        run_setup
        ;;
    *)
        show_usage
        ;;
esac
