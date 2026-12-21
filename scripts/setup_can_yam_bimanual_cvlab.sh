#!/bin/bash
# Setup CAN interfaces for the CVLAB bimanual YAM rig (YAM leaders + followers).
# This script brings up all 4 CAN interfaces required for the system:
# - can_leader_l: Left leader arm (teaching handle)
# - can_leader_r: Right leader arm (teaching handle)
# - can_follower_l: Left follower arm
# - can_follower_r: Right follower arm
#
# On this rig udev names the interfaces (/etc/udev/rules.d/90-can.rules) and
# brings them up at 1 Mbit/s when the adapters are plugged in, so this is only
# needed to recover an interface that is DOWN or in a bus-off state.
# Do NOT run it while a session is driving the arms: it takes each bus down first.

set -e

BITRATE=1000000
INTERFACES=(can_leader_l can_leader_r can_follower_l can_follower_r)

echo "Setting up CAN interfaces for the CVLAB bimanual YAM rig..."

for iface in "${INTERFACES[@]}"; do
    echo "Configuring $iface..."

    # Check if interface exists
    if ! ip link show "$iface" &> /dev/null; then
        echo "  ERROR: Interface $iface not found!"
        echo "  Make sure the CANable device is plugged in and has a persistent ID set."
        exit 1
    fi

    # Bring down first (in case it's already up)
    sudo ip link set "$iface" down 2>/dev/null || true

    # Configure and bring up
    sudo ip link set "$iface" type can bitrate $BITRATE
    sudo ip link set "$iface" up

    # Verify it's up
    if ip link show "$iface" | grep -q "state UP"; then
        echo "  ✓ $iface is UP"
    else
        echo "  ✗ Failed to bring up $iface"
        exit 1
    fi
done

echo ""
echo "All CAN interfaces are ready!"
echo ""
echo "Interface status:"
ip -brief link show | grep can

echo ""
echo "You can now run:"
echo "  uv run rr-session configs/yam/yam_bimanual_yam_leader_cvlab.yaml"
