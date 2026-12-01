#!/bin/bash
# Confirm fail-closed startup with an unreachable TEST-NET endpoint and test CA.
# This is not a successful VPN, disconnect/reconnect, or provider port-forward test.
set -euo pipefail
image=${1:-maintenance/arch-qbittorrentvpn:dev}
name="qbit-maintenance-failclosed-$$"
fixture=$(mktemp -d)
cleanup() {
    docker rm -fv "$name" >/dev/null 2>&1 || true
    rm -rf "$fixture"
}
trap cleanup EXIT
mkdir -p "$fixture/openvpn"
certificate_dir=$fixture
if command -v cygpath >/dev/null; then certificate_dir=$(cygpath -m "$fixture"); fi
openssl req -x509 -newkey rsa:2048 -nodes -days 1 -subj /CN=maintenance-test \
    -keyout "$certificate_dir/test.key" -out "$certificate_dir/openvpn/ca.crt" >/dev/null 2>&1
cat > "$fixture/openvpn/test.ovpn" <<'EOF'
client
dev tun
proto udp
remote 192.0.2.1 1194
resolv-retry infinite
nobind
remote-cert-tls server
ca ca.crt
auth-user-pass
verb 3
EOF
docker create --name "$name" --cap-add NET_ADMIN --device /dev/net/tun \
    -v /config -v /data -e VPN_ENABLED=yes -e VPN_CLIENT=openvpn \
    -e VPN_PROV=custom -e VPN_USER=test -e VPN_PASS=test \
    -e LAN_NETWORK=192.0.2.0/24 "$image" >/dev/null
docker cp "$certificate_dir/openvpn" "$name:/config/"
docker start "$name" >/dev/null
ready=false
for attempt in {1..30}; do
    if docker logs "$name" 2>&1 | grep -q 'Starting OpenVPN (non daemonised)'; then
        ready=true
        break
    fi
    sleep 2
done
[[ "$ready" == true ]] || { docker logs --tail 60 "$name" >&2; exit 1; }
docker exec "$name" bash -euc '
    pgrep -x openvpn >/dev/null
    ! pgrep -x qbittorrent-nox >/dev/null
    policies=$(iptables -S)
    for chain in INPUT OUTPUT FORWARD; do
        grep -q -- "^-P $chain DROP$" <<< "$policies"
    done
    # IPv6 must either be disabled by the host or protected by DROP policies.
    if ip -6 route show default | grep -q .; then
        v6policies=$(ip6tables -S)
        for chain in INPUT OUTPUT FORWARD; do
            grep -q -- "^-P $chain DROP$" <<< "$v6policies"
        done
    fi
    ! maintenance-healthcheck.sh >/dev/null 2>&1
    # Bypass DNS so the blocked HTTPS check cannot pass from a DNS failure alone.
    ! curl -kfsS --noproxy "*" --connect-timeout 3 --max-time 5 https://1.1.1.1/ >/dev/null 2>&1
'
echo 'PASS: unreachable VPN keeps qBittorrent stopped and external IPv4 blocked'
