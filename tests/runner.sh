# The setup script for tests: replaces GitHub's runner with one that starts Postgres in Docker, looks at what it can
# reach, and stays for as long as the fake GitHub says.
docker pull -q mirror.gcr.io/library/postgres:18-alpine
cat > /opt/runner/run.sh <<'S'
#!/bin/bash
sleep 3
docker run -d --name pg -e POSTGRES_PASSWORD=x -p 5437:5432 mirror.gcr.io/library/postgres:18-alpine
for i in $(seq 50); do docker exec pg pg_isready -h 127.0.0.1 -U postgres && break; sleep 0.2; done
mkdir -p /opt/runner/_diag/pages; echo "2026-12-26T10:00:00.0000000Z checking the code" > /opt/runner/_diag/pages/a_1.log
echo "kept: $(cat ~/.cache/before 2> /dev/null || echo nothing)"; mkdir -p ~/.cache; echo "from $(hostname)" > ~/.cache/before
echo "cpus $(nproc) user $(whoami)"
read -r seconds near <<< "$(base64 -d <<< "$ACTIONS_RUNNER_INPUT_JITCONFIG")"
places="github.com:443 localtest.me:4777 $near"
for p in $places; do nc -zw 5 "${p%:*}" "${p#*:}" && echo "$p connected" || echo "$p refused"; done
outside="$(getent ahostsv4 github.com | awk 'NR == 1 {print $1}'):443"
# A job can become root, take the rules away and ask the Mac itself.
sudo nft flush ruleset
sudo python3 - $outside $near <<'P'
import socket, sys
for place in sys.argv[1:]:
    address, port = place.split(":")
    s = socket.socket(socket.AF_VSOCK)
    s.settimeout(20)
    s.connect((2, 1025))
    s.sendall(socket.inet_aton(address) + int(port).to_bytes(2, "big"))
    print(place, "reached by root" if s.recv(1) else "refused to root", flush=True)
P
trap "echo interrupted; exit" INT
sleep "$seconds" & wait
S
