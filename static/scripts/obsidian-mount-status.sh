#!/usr/bin/env bash

# Use 'mountpoint' to strictly check if the directory is an active mount
if mountpoint -q "$HOME/vault"; then
  # Unlocked state (Open Padlock icon)
  echo '{"text": "󰌿", "class": "unlocked", "tooltip": "Vault Mounted"}'
else
  # Locked state (Closed Padlock icon)
  echo '{"text": "󰌾", "class": "locked", "tooltip": "Vault Locked"}'
fi
