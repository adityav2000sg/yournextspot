#!/bin/zsh
# GitHub's runner only: our server from the folder given, on an empty database, at localhost:8099. Nothing here is real.
set -euo pipefail
brew install -q postgresql@17 >/dev/null 2>&1
export PATH="$(brew --prefix postgresql@17)/bin:$PATH" LC_ALL=en_US.UTF-8
initdb -D "$RUNNER_TEMP/pg" -U postgres --auth=trust >/dev/null
pg_ctl -D "$RUNNER_TEMP/pg" -l "$RUNNER_TEMP/pg.log" -w start >/dev/null
createdb -U postgres -h localhost chili
export DATABASE_URL=postgresql://postgres@localhost:5432/chili PORT=8099 UPLOAD_DIR="$RUNNER_TEMP/uploads" PUBLIC_MEDIA_BASE=http://localhost:8099 PUBLIC_WEB_BASE=http://localhost:8099 FORCE_STORE_UPDATE=off
mkdir -p "$UPLOAD_DIR"
cd "$1"
npm ci --no-audit --no-fund --loglevel=error >/dev/null
cd server
npx prisma generate >/dev/null
# A busy runner can take longer to answer than Prisma waits. Postgres is up by now, so ask again.
for i in {1..6}; do npx prisma migrate deploy >/dev/null && break; [[ $i == 6 ]] && exit 1; sleep 5; done
nohup npx tsx src/index.ts > "$RUNNER_TEMP/server.log" 2>&1 &
for i in {1..60}; do curl -s -m 2 -o /dev/null http://localhost:8099/api/health && { echo "Server up"; exit 0 }; sleep 1; done
tail -30 "$RUNNER_TEMP/server.log"; exit 1
