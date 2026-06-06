# Iran → Germany VLESS relay over SSH tunnels

Client connects to the **Iran VPS** over VLESS (low latency, domestic IP), and
that traffic is pushed out through **3 resilient SSH SOCKS5 tunnels** to the
**Germany VPS**, so the real exit IP is German.

```
Client ──VLESS──► Iran VPS ──► socks 127.0.0.1:1080 ─┐
                  (3x-ui /     socks 127.0.0.1:1081 ─┼─SSH─► Germany VPS ──► Internet
                   xray)       socks 127.0.0.1:1082 ─┘                     (German IP)
```

The **"3 free ports"** are three independent `autossh` tunnels (1080/1081/1082).
xray load-balances across them (round-robin) for more throughput and so one
dropped tunnel doesn't kill the service.

## Files

| File | Where it runs | Purpose |
|------|---------------|---------|
| `iran/setup-tunnel.sh` | Iran VPS (root) | installs autossh, makes SSH key, starts 3 SOCKS tunnels |
| `iran/autossh-socks@.service` | Iran VPS | systemd template, one instance per port |
| `iran/install-3xui.sh` | Iran VPS (root) | installs the 3x-ui panel |
| `germany/setup-germany.sh` | Germany VPS (root) | creates locked-down `tunnel` user + authorizes Iran key |
| `xray/outbounds-and-routing.json` | paste into 3x-ui | routes all client traffic out via Germany |

---

## Step-by-step

### 1. Iran VPS — create the tunnels (generates the key)
```bash
# copy this folder to the Iran server, then:
cd iran
sudo GERMANY_HOST=<GERMANY_PUBLIC_IP> GERMANY_SSH_USER=tunnel ./setup-tunnel.sh
```
It prints a **public key** and pauses. Copy that key.

### 2. Germany VPS — authorize the Iran key
```bash
# copy germany/ to the Germany server, then paste the key from step 1:
cd germany
sudo ./setup-germany.sh "ssh-ed25519 AAAA...whatever iran-tunnel"
```
Open **only** the SSH port (default 22) to the Iran server's IP in your cloud
firewall / `ufw`.

### 3. Iran VPS — finish
Go back to the paused `setup-tunnel.sh` terminal and press **ENTER**. It starts
the 3 tunnels and tests each one — you should see your **German IP** printed 3x:
```
port 1080 -> 203.0.113.45
port 1081 -> 203.0.113.45
port 1082 -> 203.0.113.45
```

### 4. Iran VPS — install 3x-ui
```bash
cd iran
sudo ./install-3xui.sh
```
Set a panel username, password, port and a random `webBasePath` when prompted.

### 5. Point xray's outbound at the tunnels
Panel → **Settings → Xray Configuration**. Merge the contents of
`xray/outbounds-and-routing.json` into the config (keep your `inbounds`,
replace `outbounds` and `routing`). Save, then **Restart Xray**.

### 6. Create the VLESS inbound + client
Panel → **Inbounds → Add Inbound**:
- **Protocol:** VLESS
- **Port:** e.g. `443` (or any port you open on the Iran firewall)
- **Security:** Reality (recommended) or TLS, or `none` for a quick test
- Add a **Client** (a UUID is generated) — that's your customer.

Then click the client's **QR / "Get config"** to get the `vless://...` link and
hand it to your client. They import it into v2rayNG / v2rayN / Hiddify / etc.

### 7. Verify end-to-end
Connect a client through the VLESS config and open <https://ifconfig.me> →
it must show the **German IP**. Done.

---

## Operations

```bash
# status of the 3 tunnels
systemctl status 'autossh-socks@*'
# restart one
sudo systemctl restart autossh-socks@1080
# what's listening
ss -tlnp | grep -E '108[0-2]'
# test a tunnel directly (should print the German IP)
curl --socks5-hostname 127.0.0.1:1080 https://ifconfig.me
```

The tunnels auto-start on boot and auto-reconnect (autossh + `Restart=always`).

## Important notes & gotchas

- **TCP only.** `ssh -D` does not carry UDP, so QUIC won't traverse. The config
  blocks UDP/443 so browsers fall back to TCP (fixes YouTube/Google). Plain UDP
  apps (some games, WireGuard-over-UDP) won't work through this path.
- **DNS is resolved in Germany** (xray sends the hostname to the SOCKS proxy via
  `socks5-hostname`), so there's no DNS leak to Iranian resolvers.
- **Single SSH bottleneck:** one TCP connection per tunnel can suffer TCP-over-TCP
  meltdown under loss. Three tunnels + round-robin mitigates this; add more ports
  in `SOCKS_PORTS` (and matching outbounds) if you need more capacity.
- **Use Reality** on the VLESS inbound for the best resistance to detection from
  inside Iran. `none`/`tls` is fine for testing.
- **Firewall:** Iran VPS exposes the VLESS port to clients; Germany VPS exposes
  SSH only to the Iran VPS IP.

## Scaling to more/fewer ports
Change the ports in one place and re-run:
```bash
sudo SOCKS_PORTS="1080 1081 1082 1083" GERMANY_HOST=<ip> ./iran/setup-tunnel.sh
```
Then add a matching `germany-4` socks outbound (port 1083) to the xray config.
