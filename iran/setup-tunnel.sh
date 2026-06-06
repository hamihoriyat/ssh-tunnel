#!/usr/bin/env bash
#
# Run this ON THE IRAN VPS as root (or with sudo).
# It sets up 3 resilient SSH SOCKS5 tunnels (autossh) to the Germany VPS,
# each listening on 127.0.0.1 so only the local xray/3x-ui can use them.
#
# Edit the CONFIG block (or export the vars) before running.
#
set -euo pipefail

# ----------------------------- CONFIG ---------------------------------------
GERMANY_HOST="${GERMANY_HOST:-CHANGE_ME_GERMANY_IP}"   # Germany VPS public IP / hostname
GERMANY_SSH_PORT="${GERMANY_SSH_PORT:-22}"
GERMANY_SSH_USER="${GERMANY_SSH_USER:-tunnel}"
SOCKS_PORTS=(${SOCKS_PORTS:-1080 1081 1082})            # the "3 free ports"
SVC_USER="tunnel-svc"                                   # local unprivileged service user
# ----------------------------------------------------------------------------

if [[ $EUID -ne 0 ]]; then echo "ERROR: run as root (sudo)." >&2; exit 1; fi
if [[ "$GERMANY_HOST" == "CHANGE_ME_GERMANY_IP" ]]; then
  echo "ERROR: set GERMANY_HOST (edit this script or 'export GERMANY_HOST=...')." >&2
  exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# 1. Dependencies
echo "[*] installing autossh + openssh-client..."
apt-get update -qq
apt-get install -y autossh openssh-client curl

# 2. Local unprivileged user that runs the tunnels
if ! id -u "$SVC_USER" >/dev/null 2>&1; then
  useradd --system --create-home --shell /usr/sbin/nologin "$SVC_USER"
  echo "[+] created service user '$SVC_USER'"
fi

# 3. Key material + config dir (readable only by the service user)
install -d -m 750 -o "$SVC_USER" -g "$SVC_USER" /etc/ssh-tunnel
if [[ ! -f /etc/ssh-tunnel/id_ed25519 ]]; then
  sudo -u "$SVC_USER" ssh-keygen -t ed25519 -N "" -C "iran-tunnel" -f /etc/ssh-tunnel/id_ed25519
  echo "[+] generated tunnel SSH keypair"
fi
chown "$SVC_USER:$SVC_USER" /etc/ssh-tunnel/id_ed25519*
chmod 600 /etc/ssh-tunnel/id_ed25519

# 4. Environment file consumed by the systemd unit
cat > /etc/ssh-tunnel/tunnel.env <<EOF
GERMANY_HOST=${GERMANY_HOST}
GERMANY_SSH_PORT=${GERMANY_SSH_PORT}
GERMANY_SSH_USER=${GERMANY_SSH_USER}
EOF
chmod 640 /etc/ssh-tunnel/tunnel.env
chown root:"$SVC_USER" /etc/ssh-tunnel/tunnel.env
touch /etc/ssh-tunnel/known_hosts
chown "$SVC_USER:$SVC_USER" /etc/ssh-tunnel/known_hosts

# 5. Install the systemd template unit
install -m 644 "$SCRIPT_DIR/autossh-socks@.service" /etc/systemd/system/autossh-socks@.service
systemctl daemon-reload

echo
echo "=============================================================="
echo " ADD THIS PUBLIC KEY TO THE GERMANY SERVER FIRST:"
echo "--------------------------------------------------------------"
cat /etc/ssh-tunnel/id_ed25519.pub
echo "--------------------------------------------------------------"
echo " On Germany run:  sudo ./setup-germany.sh \"\$(paste key above)\""
echo "=============================================================="
echo
read -r -p "Press ENTER once the key is added on Germany to start the tunnels... " _

# 6. Enable + start one tunnel per port
for p in "${SOCKS_PORTS[@]}"; do
  systemctl enable --now "autossh-socks@${p}.service"
  echo "[+] started autossh-socks@${p} (SOCKS5 on 127.0.0.1:${p})"
done

sleep 4
echo
echo "[*] verifying tunnels (each should print a German IP):"
for p in "${SOCKS_PORTS[@]}"; do
  ip=$(curl -s --max-time 15 --socks5-hostname 127.0.0.1:${p} https://ifconfig.me || echo "FAILED")
  echo "    port ${p} -> ${ip}"
done
echo
echo "DONE. Next: install 3x-ui ->  sudo ./install-3xui.sh"
