#!/bin/bash
# Uses disposable anonymous volumes and no external network, ports or credentials.
set -euo pipefail
image=${1:-maintenance/arch-qbittorrentvpn:dev}
name="qbit-maintenance-smoke-$$"
cleanup() { docker rm -fv "$name" >/dev/null 2>&1 || true; }
trap cleanup EXIT
docker run -d --name "$name" --network none --cap-add NET_ADMIN -v /config -v /data \
    -e VPN_ENABLED=no -e WEBUI_PORT=18080 -e PUID=99 -e PGID=100 \
    "$image" >/dev/null
wait_for_ui() {
    for attempt in {1..45}; do
        if docker exec "$name" maintenance-healthcheck.sh >/dev/null 2>&1; then return; fi
        sleep 2
    done
    docker logs --tail 60 "$name" >&2
    return 1
}
wait_for_ui
docker exec "$name" bash -euc '
    test "$(stat -c %u /config/qBittorrent/config/qBittorrent.conf)" = 99
    test "$(stat -c %g /config/qBittorrent/config/qBittorrent.conf)" = 100
    test "$(curl -s -o /dev/null -w "%{http_code}" --max-time 5 http://127.0.0.1:18080/)" = 200
    echo persistence-check > /config/maintenance-smoke-marker
    qbittorrent-nox --version
    test -s /usr/share/maintenance/packages.txt
'
docker restart "$name" >/dev/null
wait_for_ui
docker exec "$name" grep -q persistence-check /config/maintenance-smoke-marker
docker exec "$name" bash -euc '
    ip link add maintenance-tun type dummy
    ip addr add 192.0.2.10/24 dev maintenance-tun
    ip link set maintenance-tun up
    echo 192.0.2.10 > /tmp/getvpnip
    VPN_ENABLED=yes maintenance-healthcheck.sh
    ip link set maintenance-tun down
    # Its IP remains assigned. Readiness must still reject the down interface.
    ! VPN_ENABLED=yes maintenance-healthcheck.sh
    ! HEALTHCHECK_COMMAND=false HEALTHCHECK_ACTION="touch /tmp/health-action-ran" maintenance-healthcheck.sh
    test -f /tmp/health-action-ran
'
echo 'PASS: qBittorrent WebUI, custom port, UID/GID and restart persistence'
echo 'PASS: down-interface readiness regression and custom healthcheck action'
