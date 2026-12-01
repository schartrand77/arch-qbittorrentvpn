# Initial experimental validation — 2026-11-30

Built both images locally on Docker Desktop/linux-amd64. The VPN base uses source
commit `54ed051ed7edb2e19385b2943f6627633dcf309d`. Application runtime versions:
qBittorrent 5.3.1, OpenVPN 2.7.9, dumb-init 1.2.5.

## Passed

- Independent VPN and application image builds; signed Arch package installation.
- Offline endpoint separation for PIA, multiple endpoints, custom providers and
  literal IPs; runtime command, provenance and shell syntax checks.
- Isolated application startup with no external network: WebUI, non-default port,
  PUID/PGID, appdata persistence across restart.
- Readiness rejects an administratively down interface retaining its assigned IP;
  custom healthcheck failure actions run while preserving failure status.
- Unreachable custom VPN startup: qBittorrent stays stopped, IPv4 DROP policies
  stay in place, external HTTPS is blocked and readiness fails.
- Separate, empty test container on Unraid using PIA OpenVPN/Montreal: authenticated
  connection, public egress IP differs from direct egress, assigned PIA port matches
  qBittorrent's configured port, random port disabled, no torrents loaded.
- With VPN up, explicit direct HTTPS via eth0 is blocked. With OpenVPN frozen and
  tun0 brought down, readiness fails and external IPv4 HTTPS and public DNS fail.
- After restarting OpenVPN, VPN/WebUI readiness recovers and the current assigned
  PIA port again matches qBittorrent.

## Observations and limits

The PIA pool included connection timeouts. During recovery testing, retries were
advanced with SIGUSR1 to reach the same server that initially connected. Recovery
was demonstrated after those retries; a bounded automatic recovery time across
all provider endpoints has not been established. Initial Docker Desktop handshakes
also timed out, so successful provider integration was checked on Unraid.

This is not a comprehensive security audit. No public inbound-port reachability
probe, packet-capture DNS audit, IPv6-enabled WAN test, production torrent-state
migration, other provider, WireGuard or ARM64 validation has been completed.

Only the experimental test image tag was loaded onto Unraid. The production
container, its image selection, settings, appdata and torrents were not changed.
Disposable containers/volumes and private local test fixtures were removed.
These results support further experimental testing, not a production-ready claim.
