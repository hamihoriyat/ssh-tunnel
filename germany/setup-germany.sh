#!/usr/bin/env bash
#
# Run this ON THE GERMANY VPS as root (or with sudo).
# It creates a locked-down user dedicated to the SSH tunnel and authorizes
# the Iran server's public key. The tunnel user gets NO shell and is only
# allowed to do TCP forwarding (which is all `ssh -D` needs).
#
# Usage:
#   sudo ./setup-germany.sh "ssh-ed25519 AAAA... iran-tunnel"
#
set -euo pipefail

TUNNEL_USER="${TUNNEL_USER:-tunnel}"
IRAN_PUBKEY="${1:-}"

if [[ -z "$IRAN_PUBKEY" ]]; then
  echo "ERROR: pass the Iran server's public key as the first argument." >&2
  echo "       (you get it from the output of iran/setup-tunnel.sh)" >&2
  exit 1
fi

if [[ $EUID -ne 0 ]]; then
  echo "ERROR: run as root (sudo)." >&2
  exit 1
fi

# 1. Create the dedicated tunnel user (no password, nologin shell).
if ! id -u "$TUNNEL_USER" >/dev/null 2>&1; then
  useradd --create-home --shell /usr/sbin/nologin "$TUNNEL_USER"
  echo "[+] created user '$TUNNEL_USER'"
else
  echo "[=] user '$TUNNEL_USER' already exists"
fi

# 2. Install the Iran server's public key.
SSH_DIR="/home/$TUNNEL_USER/.ssh"
install -d -m 700 -o "$TUNNEL_USER" -g "$TUNNEL_USER" "$SSH_DIR"
AUTH="$SSH_DIR/authorized_keys"
touch "$AUTH"
if ! grep -qxF "$IRAN_PUBKEY" "$AUTH"; then
  echo "$IRAN_PUBKEY" >> "$AUTH"
  echo "[+] authorized Iran public key"
else
  echo "[=] key already authorized"
fi
chown "$TUNNEL_USER:$TUNNEL_USER" "$AUTH"
chmod 600 "$AUTH"

# 3. Make sure sshd allows TCP forwarding (needed for `ssh -D`), but keep the
#    tunnel user from getting a shell / port-binding it doesn't need.
DROPIN="/etc/ssh/sshd_config.d/zz-tunnel.conf"
cat > "$DROPIN" <<EOF
# Added by setup-germany.sh — settings for the Iran tunnel user.
Match User ${TUNNEL_USER}
    AllowTcpForwarding yes
    X11Forwarding no
    AllowAgentForwarding no
    PermitTTY no
    GatewayPorts no
    PermitOpen any
    ForceCommand /usr/sbin/nologin
EOF
echo "[+] wrote $DROPIN"

# ForceCommand + nologin: blocks interactive use but `ssh -N -D` (no command,
# pure forwarding) still works fine.

sshd -t && systemctl reload ssh 2>/dev/null || systemctl reload sshd
echo "[+] sshd reloaded"

echo
echo "DONE. From the Iran server you should now be able to run:"
echo "  ssh -i /etc/ssh-tunnel/id_ed25519 -N -D 1080 ${TUNNEL_USER}@<this-server-ip>"
echo
echo "Open ONLY the SSH port to the Iran server's IP in your firewall."
