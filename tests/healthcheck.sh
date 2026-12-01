#!/bin/bash
# Local readiness only; full leak/port-forward checks belong in integration tests.
check_health() {
    if [[ -n "${HEALTHCHECK_COMMAND:-}" ]]; then
        bash -c "$HEALTHCHECK_COMMAND"
        return $?
    fi
    pgrep -x qbittorrent-nox >/dev/null || return 1
    if [[ "${VPN_ENABLED,,}" != no ]]; then
        [[ ! -e /tmp/tunneldown && -s /tmp/getvpnip ]] || return 1
        vpn_ip=$(cat /tmp/getvpnip)
        # A down interface can retain its address; it must also be administratively up.
        ip -4 -o addr show up | grep -F " $vpn_ip/" >/dev/null || return 1
    fi
    config=/config/qBittorrent/config/qBittorrent.conf
    scheme=http
    if grep -q '^WebUI\\HTTPS\\Enabled=true' "$config"; then scheme=https; fi
    status=$(curl --insecure --silent --output /dev/null --write-out '%{http_code}' --max-time 5 "$scheme://127.0.0.1:${WEBUI_PORT:-8080}/") || return 1
    [[ "$status" == 200 || "$status" == 401 || "$status" == 403 ]]
}
if check_health; then
    exit 0
else
    result=$?
    if [[ -n "${HEALTHCHECK_ACTION:-}" ]]; then bash -c "$HEALTHCHECK_ACTION"; fi
    exit "$result"
fi
