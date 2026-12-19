#!/bin/bash

# Define your wireless interface (e.g., wlan0 or wlp2s0)
INTERFACE="wlan0"

# Gateway IP address
GATEWAY="192.168.0.1"

# Ping the gateway to check network connectivity
if ! ping -c 2 "$GATEWAY" > /dev/null 2>&1; then
    echo "Network disconnected. Restarting Wi-Fi..."
    # Bring the interface down and up
    sudo ifconfig $INTERFACE down
    sleep 2
    sudo ifconfig $INTERFACE up
else
    echo "Network is connected."
fi
