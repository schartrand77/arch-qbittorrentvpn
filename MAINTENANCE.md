# Maintaining qBittorrentVPN

Experimental continuation of Binhex's GPL-3.0 runtime under `schartrand77`.
Initial validation target: Unraid/linux-amd64, PIA over OpenVPN. Existing `/config`,
download mounts, torrent state, PUID/PGID, proxy options and WebUI port settings
retain their upstream layout. No production migration is automated.

## Owned build chain

- `arch-int-vpn` builds directly from the official Arch Linux image with
  attributed, checked-in runtime helpers. No Binhex registry image or mutable
  build-script download is needed.
- CI checks out `schartrand77/arch-int-vpn` at the exact commit recorded in
  `build/vpn-base.ref`, builds it locally, then builds this application from it.
- `BASE_IMAGE` is configurable. The Dockerfile default is our GHCR `:dev` base;
  local paired builds and CI do not depend on that image being published.
- Arch packages are signed, updated as a whole system, and recorded at
  `/usr/share/maintenance/packages.txt`. Removed the obsolete `geoip` dependency;
  qBittorrent uses its current supported package dependencies.

From a parent directory containing both checked-out repos, use the revision in
`build/vpn-base.ref` for the VPN checkout, then:

```bash
docker build -t maintenance/arch-int-vpn:dev ../arch-int-vpn
docker build --build-arg BASE_IMAGE=maintenance/arch-int-vpn:dev -t maintenance/arch-qbittorrentvpn:dev .
bash tests/image-smoke.sh
bash tests/vpn-failure.sh
```

Run the application commands from this repository. Tests need Bash, OpenSSL and
Docker with Linux containers and NET_ADMIN/TUN support. On Windows Git Bash,
set `MSYS_NO_PATHCONV=1` for Docker commands; the fixture handles Windows paths.

## Automated validation

`image-smoke.sh` uses no external network, published ports, credentials or user
data. It verifies WebUI startup, a non-default WebUI port, UID/GID and persistence
across restart. A dummy interface confirms that a down interface retaining its IP
fails readiness; a custom healthcheck action is also exercised. The test then
removes its container and anonymous volumes.

`vpn-failure.sh` uses a generated test CA and an unreachable TEST-NET endpoint.
It checks that qBittorrent remains stopped, the healthcheck fails, IPv4 firewall
policies remain DROP, external HTTPS cannot escape, and IPv6 DROP policies are
present when the host has an IPv6 default route. It removes its fixtures afterward.
This is a startup failure test, not a successful VPN or a disconnect/reconnect test.

For an opt-in real PIA test, keep a private file containing `VPN_USER` and
`VPN_PASS` outside the repository, plus a directory containing one OpenVPN profile
and its certificates, then run:

```bash
python tests/pia-integration.py --env-file /private/pia.env --openvpn-dir /private/openvpn
```

Use `--docker-host ssh://your-unraid-alias` to test on Unraid after loading the same
image there. The harness publishes no host ports, uses empty disposable appdata,
prints no credentials/raw logs, checks forwarding configuration and public egress,
induces tunnel loss, checks blocked external IPv4/public DNS, and checks recovery.
It removes its container, volumes and temporary credentials afterward. Real PIA
credentials are deliberately not part of repository CI.

See [VALIDATION.md](VALIDATION.md) for the measured initial results and limits.

The image healthcheck checks the process, active VPN IP when enabled, tunnel-down
marker and local WebUI. It does not prove provider port forwarding or DNS privacy.

## Experimental publishing

Owned workflows build and test the locked base and application. The manual
`Experimental qBittorrentVPN image` workflow publishes only when `publish=true`,
using `GITHUB_TOKEN` to push `dev` and `sha-<commit>` tags to
`ghcr.io/schartrand77/arch-qbittorrentvpn`. It never publishes `latest`.
Check GHCR visibility before anonymous pulls; prefer a recorded digest for testing
and rollback rather than relying on a mutable development tag.

## Before replacing a production Unraid container

1. Validate PIA authentication, distinct VPN egress, assigned port forwarding and
   qBittorrent's applied port in an isolated container with no torrents loaded.
2. Exercise tunnel loss and reconnection. Check application-namespace IPv4/IPv6
   egress and DNS behavior with the tunnel both up and down.
3. Test a stopped-container copy of appdata, preserving all download path mappings.
   Never run two instances against the same torrent state directory.
4. Record current image digest and template, and keep a stopped-container appdata
   backup. Rehearse restoring both the original image and appdata snapshot.
5. Use a separate test appdata directory and a free host WebUI port. Install the
   development image only after these checks pass; production is unchanged here.

ARM64, WireGuard and other providers retain upstream code but are not validated
support targets for this initial fork.
