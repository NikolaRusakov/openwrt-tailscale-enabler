# Tailscale subnet router on Asuswrt-Merlin

A setup for an Asus router on Asuswrt-Merlin (or GNUton's Merlin builds) that survives WAN drops, firewall reloads and
reboots. Tested on an RT-AX92U (aarch64, kernel 4.1.51) with GNUton `3004.388.11_1-gnuton1` and Entware's `tailscale`
1.104.4, advertising the LAN as a subnet route. Passed: access from outside through the route, `killall
tailscaled`, `service restart_firewall`, a reboot, and the WAN cable pulled for 90 s (router stayed responsive;
`tailscaled` was restarted by the firewall hook 6 s after the link returned).

It replaces this fork's earlier Merlin attempt (`jffs/addons/tailscale`, `tmp/mnt/router_usb/...`), which hung the
whole router after a WAN disconnect.

## Why the old attempt hung

- It used OpenWrt's `procd` and `/etc/rc.common`. Merlin has neither, so nothing restarted `tailscaled` when it died.
- It downloaded about 73 MB of binaries into `/tmp` (RAM) at every start and kept the login under `/etc` (also RAM on
  Merlin). These routers have roughly 120-150 MB free. Running out of memory is the likely cause of the freeze.
- Merlin reloads its firewall on WAN events, which drops `tailscaled`'s iptables chains. Nothing restored them.
- The README's `services-start` step used `<<` where `>>` was meant, so it never started at boot.

## What this does instead

| Piece | Where on the router | Job |
| --- | --- | --- |
| Entware `tailscale` package | USB stick (ext4) under `/opt` | Binaries off RAM |
| `S06tailscaled` | `/opt/etc/init.d/`, master copy in `/jffs/tailscale/` | Login state on JFFS (survives a dead stick), `GOMEMLIMIT`, TUN module |
| `tailscale-check` | `/jffs/scripts/`, cron every minute | Restarts `tailscaled` if it is gone, hangs (3 failed checks in a row) or lost its `ts-forward` chain; logs memory; restores the init script after `opkg upgrade` |
| `firewall-start.snippet` | appended to `/jffs/scripts/firewall-start` | Restarts `tailscaled` after every firewall reload so its chains come back |
| `services-start.snippet` | appended to `/jffs/scripts/services-start` | Adds the cron entry at boot (`cru` entries do not survive reboots) |
| `post-mount.snippet` | appended to `/jffs/scripts/post-mount` | Turns on a swap file on the stick, swappiness 10 |

Merlin's busybox has no `timeout` command; `tailscale-check` times out its status call in shell. It never restarts
`tailscaled` while `tailscale up`, `login` or `set` is running, so a login cannot be cut off.

## Install

1. Firmware: Asuswrt-Merlin or GNUton. Administration > System: Enable JFFS custom scripts **Yes**, Enable SSH **LAN only**,
   add your public key.
2. A USB stick, formatted ext4 with the label `entware` (the swap hook expects `/tmp/mnt/entware`). Use the USB 2.0 port
   if there is one: USB 3 can disturb 2.4 GHz Wi-Fi.
3. On the router: `amtm`, then install Entware to the stick.
4. Optional swap, 512 MB:
   ```sh
   dd if=/dev/zero of=/tmp/mnt/entware/myswap.swp bs=1M count=512
   chmod 600 /tmp/mnt/entware/myswap.swp && mkswap /tmp/mnt/entware/myswap.swp && swapon /tmp/mnt/entware/myswap.swp
   ```
5. `opkg update && opkg install tailscale`
6. Set `GOMEMLIMIT` in `S06tailscaled` to about half of `MemAvailable` (`grep MemAvailable /proc/meminfo`), at most 128MiB.
7. From your computer: `merlin/push.sh <admin-user>@<router-ip>`. It keeps Entware's own init script as
   `/jffs/tailscale/S06tailscaled.orig`, installs the files and hooks (safe to run again) and prints the diff.
8. On the router:
   ```sh
   /opt/etc/init.d/S06tailscaled start
   tailscale up --hostname=<name> --advertise-routes=192.168.50.0/24 --accept-dns=false
   ```
   Open the printed URL, then approve the route and disable key expiry in the Tailscale admin console. Never use
   `--accept-routes` on the router itself.

## Test it

```sh
tail -f /opt/var/log/tailscale-check.log      # memory every minute, restarts and why
killall tailscaled                             # back within a minute: "restart: not running"
service restart_firewall                       # ts-forward rules back within seconds
reboot                                         # stick, Entware, swap and tailscaled all return; still logged in
```

Then pull the WAN cable for two minutes: the router must stay responsive and the route must recover without a reboot.

## Upgrading Tailscale

`opkg upgrade tailscale` overwrites `/opt/etc/init.d/S06tailscaled`. `tailscale-check` copies the JFFS master back within
a minute (`restored init script` in its log); then `/opt/etc/init.d/S06tailscaled restart`.

## Undo

```sh
cru d tailscale-check; /opt/etc/init.d/S06tailscaled stop; opkg remove tailscale
```

Delete the `tailscale (openwrt-tailscale-enabler/merlin)` blocks from `/jffs/scripts/firewall-start`, `services-start` and
`post-mount`, remove `/jffs/scripts/tailscale-check` and `/jffs/tailscale`, then the machine in the admin console.
