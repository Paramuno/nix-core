#!/usr/bin/env bash

# Define these explicitly so they are easy to pass into Kitty
export GNUPGHOME="$HOME/.local/share/gnupg"
VC_BIN="/run/current-system/sw/bin/veracrypt"
CONTAINER="$HOME/.local/share/vault_container.md"
MOUNT_POINT="$HOME/vault"
# Define a unique ID for vault notifications
NOTIF_ID=5555

if mountpoint -q "$MOUNT_POINT"; then
  dunstify -r "$NOTIF_ID" -u normal -a "Vault" "Closing Obsidian and locking..."

  # Surgical kill: Silence standard error to hide the 'No such process' warnings
  pgrep -f "obsidian" | grep -v -e "^$$\$" -e "obsidian-mount-status.sh" | xargs -r kill -9 2>/dev/null
  sleep 2

  # Text-mode dismount; argv must match the sudo rule in veracrypt.nix
  if sudo -n "$VC_BIN" -t -d; then
    gpgconf --reload gpg-agent
    dunstify -r "$NOTIF_ID" -u low -a "Vault" "Vault Locked"
  else
    dunstify -r "$NOTIF_ID" -u critical -a "Vault" "Error: Could not unmount!"
  fi
else
  # We launch Kitty and pass a script string to it.
  kitty --class="vault-pass" -T "Vault Authentication" bash -c "
        # 1. Re-export the GPG home inside this new window
        export GNUPGHOME='$GNUPGHOME'
        
        # 2. Tell GPG: 'Use THIS window for the password prompt'
        export GPG_TTY=\$(tty)
        gpg-connect-agent updatestartuptty /bye > /dev/null 2>&1
        
        # 3. Tty pinentry for this call only (set after updatestartuptty so it doesn't stick)
        if PINENTRY_USER_DATA=tty pass show obsidian-vault | sudo -n '$VC_BIN' --text --non-interactive --stdin --fs-options=nosuid,nodev --mount '$CONTAINER' '$MOUNT_POINT'; then
            echo 'Success! Mounting vault...'
            sleep 1
        else
            echo '---------------------------------------'
            echo 'ERROR: Mount failed.'
            echo 'Check if your Master Password was correct.'
            echo 'Press any key to close this window...'
            read -n 1
        fi
    "

  # Now check if the mount actually happened
  if mountpoint -q "$MOUNT_POINT"; then
    setsid -f obsidian >/dev/null 2>&1
    dunstify -r "$NOTIF_ID" -u low -a "Vault" "Vault Unlocked"
  fi
fi
