# The setup script for tests: replaces GitHub's runner with one that starts Postgres in Docker, looks at what it can
# reach, and stays for as long as the fake GitHub says.
docker pull -q mirror.gcr.io/library/postgres:18-alpine
cat > /opt/runner/run.sh <<'S'
#!/bin/bash
sleep 3
echo "Running job: test"
docker run -d --name pg -e POSTGRES_PASSWORD=x -p 5437:5432 mirror.gcr.io/library/postgres:18-alpine
for i in $(seq 50); do docker exec pg pg_isready -h 127.0.0.1 -U postgres && break; sleep 0.2; done
mkdir -p /opt/runner/_diag/pages; echo "2026-12-26T10:00:00.0000000Z checking the code" > /opt/runner/_diag/pages/a_1.log
echo "kept: $(cat ~/.cache/before 2> /dev/null || echo nothing)"; mkdir -p ~/.cache; echo "from $(hostname)" > ~/.cache/before
echo "cpus $(nproc) user $(whoami)"
curl -sm 3 -o /dev/null http://192.168.64.1:4777/ && echo "Mac reachable" || echo "Mac blocked"
docker run --rm --entrypoint sh mirror.gcr.io/library/postgres:18-alpine -c 'wget -T 3 -qO- http://192.168.64.1:4777/seen > /dev/null 2>&1 && echo "Mac reachable from a container" || echo "Mac blocked from a container"'
trap "echo interrupted; exit" INT
sleep "$(base64 -d <<< "$ACTIONS_RUNNER_INPUT_JITCONFIG")" & wait
S
