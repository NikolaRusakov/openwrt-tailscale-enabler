#!/bin/sh
# Copy the Tailscale files to the router and hook them in. Safe to run again.
# Usage: merlin/push.sh <admin-user>@<router-ip>     (see merlin/README.md)
set -eu
R=${1:?usage: $0 user@router}
D=$(dirname "$0")
MARK='tailscale (openwrt-tailscale-enabler/merlin)'

ssh "$R" 'mkdir -p /jffs/tailscale /jffs/scripts /opt/var/log
  [ -f /jffs/tailscale/S06tailscaled.orig ] || cp /opt/etc/init.d/S06tailscaled /jffs/tailscale/S06tailscaled.orig'
ssh "$R" 'cat > /jffs/tailscale/S06tailscaled' < "$D/S06tailscaled"
ssh "$R" 'cp /jffs/tailscale/S06tailscaled /opt/etc/init.d/S06tailscaled && chmod +x /opt/etc/init.d/S06tailscaled'
ssh "$R" 'cat > /jffs/scripts/tailscale-check && chmod +x /jffs/scripts/tailscale-check' < "$D/tailscale-check"
for h in firewall-start services-start post-mount; do
  ssh "$R" "f=/jffs/scripts/$h; [ -f \$f ] || echo '#!/bin/sh' > \$f; chmod +x \$f
    if grep -qF '$MARK' \$f; then echo \"$h: already hooked\"; else cat >> \$f; echo \"$h: hooked\"; fi" < "$D/$h.snippet"
done
ssh "$R" 'cru a tailscale-check "* * * * * /jffs/scripts/tailscale-check"; cru l | grep tailscale
  echo "--- Entware original against ours:"; diff /jffs/tailscale/S06tailscaled.orig /opt/etc/init.d/S06tailscaled || true'
