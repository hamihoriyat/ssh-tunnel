#!/usr/bin/env bash
#
# Run this ON THE IRAN VPS as root, AFTER setup-tunnel.sh.
# Installs the 3x-ui panel (MHSanaei). The official installer is interactive
# the first time (it asks you to set panel username/password/port).
#
set -euo pipefail
if [[ $EUID -ne 0 ]]; then echo "ERROR: run as root (sudo)." >&2; exit 1; fi

bash <(curl -Ls https://raw.githubusercontent.com/mhsanaei/3x-ui/master/install.sh)

cat <<'EOF'

3x-ui installed.

Next steps (in the panel web UI):
  1. Log in at  http://<IRAN_IP>:<panel-port>/<webBasePath>
  2. Panel Settings -> Xray Configuration: paste the outbounds + routing from
     ../xray/outbounds-and-routing.json  (merge into the existing config).
  3. Restart Xray from the panel.
  4. Create an Inbound (VLESS) and add your client -> see README.md.

Verify exit IP after restart:
  - Connect a client through the VLESS config and visit https://ifconfig.me
    It must show the GERMAN IP.
EOF
