# Maintenance fork bootstrap

This fork starts a compatibility-focused continuation of Binhex's archived
qBittorrentVPN image. Upstream code and license attribution are retained.
No replacement image has been released or validated for production yet.

## Initial support target

- Unraid, Linux amd64, qBittorrent with PIA over OpenVPN.
- Preserve `/config`, torrent state, download mappings, PUID/PGID and WebUI settings.
- Keep existing upstream features intact while testing the initial target first.

## Build chain and release blockers

1. This Dockerfile currently uses `ghcr.io/binhex/arch-int-vpn:latest`.
   Our VPN base fork is https://github.com/schartrand77/arch-int-vpn.
2. The VPN base still uses `ghcr.io/binhex/arch-base:latest`; inventory and
   preserve or replace that dependency before claiming independent builds.
3. Both repositories inherit release workflows from `binhex/templates` and
   require upstream-specific secrets. Replace these with owned workflows using
   narrowly scoped GitHub Actions/GHCR permissions before publishing images.
4. Audit install scripts for other upstream downloads and release metadata.
   Choose explicit package versions and record image digests for rollback.

Do not change the application base image until our VPN base has been built
and tested. Do not tag an experimental image as `latest`.

## First fix

The VPN resolver places PIA website/API IPs into the firewall allowlist, then
OpenVPN incorrectly reuses that list for tunnel connections. The VPN base
branch `fix/vpn-endpoint-resolution` separates per-endpoint connection and
rotation addresses while retaining API access in the existing firewall list.
Offline regression tests cover PIA, multiple endpoints, custom providers,
and literal IP endpoints. These tests do not establish leak protection.

## Before an experimental Unraid release

- Own the build chain and publish explicitly tagged development images.
- Build a separate test container using a copy of appdata and non-conflicting
  ports; do not attach it to production torrent state concurrently.
- Confirm WebUI, PIA authentication, assigned port forwarding, download paths
  and file ownership; verify the forwarded port is applied to qBittorrent.
- Test tunnel loss, startup failures, reconnection, DNS and IPv4/IPv6 egress
  with the tunnel both up and down. Confirm fail-closed behavior from the
  application network namespace.
- Rehearse migration and rollback with stopped-container appdata backups.
- Document supported configurations and remaining limitations before release.

The live Unraid container is not changed by this bootstrap work.
