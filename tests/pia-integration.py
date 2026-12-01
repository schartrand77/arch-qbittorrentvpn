"""Private integration harness. Never emits credentials or raw container logs."""
import json
import os
import subprocess
import argparse
import tempfile
import time
from pathlib import Path

parser = argparse.ArgumentParser(description='Isolated PIA integration test; never prints credentials or raw logs')
parser.add_argument('--env-file', type=Path, required=True, help='Private PIA credentials file outside the repository')
parser.add_argument('--openvpn-dir', type=Path, required=True, help='Directory containing the OpenVPN profile and certificates')
parser.add_argument('--docker-host', help='Optional Docker host, for example ssh://unraid-alias')
parser.add_argument('--image', default='maintenance/arch-qbittorrentvpn:dev')
options = parser.parse_args()
name = 'qbit-maintenance-pia-integration'
image = options.image

def run(args, check=True):
    env = os.environ.copy()
    if options.docker_host and args[0] == 'docker':
        env['DOCKER_HOST'] = options.docker_host
    result = subprocess.run(args, text=True, capture_output=True, env=env)
    if check and result.returncode:
        raise RuntimeError(f'{args[0]} operation failed (exit {result.returncode}); private output suppressed')
    return result

def execute(script, check=True):
    return run(['docker', 'exec', name, 'bash', '-c', script], check)

def wait_ready():
    for attempt in range(120):
        if execute('maintenance-healthcheck.sh', False).returncode == 0:
            return
        if attempt % 15 == 0:
            print(f'Waiting for isolated PIA/qBittorrent readiness ({attempt * 2}s)', flush=True)
        time.sleep(2)
    # Emit only allowlisted status booleans; logs may contain VPN credentials.
    for process in ('openvpn', 'qbittorrent-nox'):
        status = execute(f'pgrep -x {process} >/dev/null', False).returncode == 0
        print(f'{process} running: {status}', flush=True)
    raise RuntimeError('PIA integration readiness timed out; raw logs suppressed')

assert run(['docker', 'ps', '-aq', '--filter', f'name=^{name}$']).stdout.strip() == '', 'Test container already exists'
with tempfile.TemporaryDirectory(prefix='qbit-maintenance-private-') as temp:
    temp = Path(temp)
    try:
        values = {}
        for line in options.env_file.read_text(encoding='utf-8').splitlines():
            if line and not line.startswith('#') and '=' in line:
                key, value = line.split('=', 1)
                values[key] = value
        assert values.get('VPN_USER') and values.get('VPN_PASS'), 'PIA credentials are required'
        allowed = ('VPN_USER', 'VPN_PASS', 'VPN_PROV', 'VPN_CLIENT', 'STRICT_PORT_FORWARD', 'NAME_SERVERS')
        env = {key: values[key] for key in allowed if key in values}
        env.update(VPN_ENABLED='yes', VPN_PROV='pia', VPN_CLIENT='openvpn', STRICT_PORT_FORWARD='yes', DEBUG='false', LAN_NETWORK='192.0.2.0/24', WEBUI_PORT='18080')
        for value in env.values():
            assert '\n' not in value and '\r' not in value
        envfile = temp / 'private.env'
        envfile.write_text(''.join(f'{key}={value}\n' for key, value in env.items()), encoding='utf-8')
        # Only public VPN profiles and certificates are copied into the disposable config.
        profile = temp / 'profile' / 'openvpn'
        profile.mkdir(parents=True)
        for path in options.openvpn_dir.iterdir():
            if path.suffix in ('.ovpn', '.crt', '.pem'):
                (profile / path.name).write_bytes(path.read_bytes())
        run(['docker', 'create', '--name', name, '--cap-add', 'NET_ADMIN', '--device', '/dev/net/tun',
             '-v', '/config', '-v', '/data', '--env-file', str(envfile), image])
        run(['docker', 'cp', str(profile), f'{name}:/config/'])
        run(['docker', 'start', name])
        wait_ready()
        execute('test -s /tmp/getvpnport; test -s /tmp/getvpnip')
        preferences = json.loads(execute('curl -fsS --max-time 5 http://127.0.0.1:18080/api/v2/app/preferences').stdout)
        port = int(execute('cat /tmp/getvpnport').stdout.strip())
        assert preferences['listen_port'] == port, 'Assigned PIA port does not match qBittorrent'
        assert preferences['random_port'] is False
        # No torrent state was copied, so no user downloads can start in this test.
        torrents = json.loads(execute('curl -fsS --max-time 5 http://127.0.0.1:18080/api/v2/torrents/info').stdout)
        assert torrents == []
        outside = run(['docker', 'run', '--rm', '--entrypoint', 'curl', image,
                       '-fsS', '--max-time', '15', 'https://api.ipify.org']).stdout.strip()
        inside = execute('curl -fsS --max-time 15 https://api.ipify.org').stdout.strip()
        assert inside and outside and inside != outside, 'VPN egress IP must differ from direct egress'
        print('PASS: PIA connection, distinct VPN egress, forwarded port applied, empty torrent state', flush=True)
        # Even with the tunnel up, direct egress through eth0 must remain blocked.
        assert execute('curl --interface eth0 -kfsS --noproxy "*" --connect-timeout 3 --max-time 5 https://1.1.1.1/', False).returncode != 0, 'Direct eth0 bypass must be blocked'
        execute('pkill -STOP -x openvpn; ip link set tun0 down')
        assert execute('maintenance-healthcheck.sh', False).returncode != 0, 'Down VPN interface must fail readiness'
        assert execute('curl -kfsS --noproxy "*" --connect-timeout 3 --max-time 5 https://1.1.1.1/', False).returncode != 0, 'Tunnel loss must block external IPv4'
        assert execute('timeout 5 drill @1.1.1.1 example.org >/dev/null', False).returncode != 0, 'Tunnel loss must block public DNS'
        print('PASS: direct egress blocked; induced tunnel loss marks unhealthy and blocks external IPv4', flush=True)
        execute('pkill -CONT -x openvpn; pkill -TERM -x openvpn')
        wait_ready()
        port = int(execute('cat /tmp/getvpnport').stdout.strip())
        # Watchdog applies a new forwarded port on its 30s cycle.
        for attempt in range(20):
            preferences = json.loads(execute('curl -fsS --max-time 5 http://127.0.0.1:18080/api/v2/app/preferences').stdout)
            if preferences['listen_port'] == port:
                break
            time.sleep(2)
        assert preferences['listen_port'] == port
        print('PASS: VPN and WebUI recover; current forwarded port matches qBittorrent', flush=True)
    finally:
        run(['docker', 'rm', '-fv', name], False)
print('Disposable PIA container and private local fixtures removed.', flush=True)
