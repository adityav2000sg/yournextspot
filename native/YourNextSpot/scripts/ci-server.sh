#!/bin/zsh
# GitHub's runner only: our server from the folder given, on an empty database, at localhost:8099. Nothing here is real.
set -euo pipefail
brew install -q postgresql@17 >/dev/null 2>&1
export PATH="$(brew --prefix postgresql@17)/bin:$PATH" LC_ALL=en_US.UTF-8
initdb -D "$RUNNER_TEMP/pg" -U postgres --auth=trust >/dev/null
pg_ctl -D "$RUNNER_TEMP/pg" -l "$RUNNER_TEMP/pg.log" -w start >/dev/null
createdb -U postgres -h localhost chili
export DATABASE_URL=postgresql://postgres@localhost:5432/chili PORT=8099 UPLOAD_DIR="$RUNNER_TEMP/uploads" PUBLIC_MEDIA_BASE=http://localhost:8099 PUBLIC_WEB_BASE=http://localhost:8099 FORCE_STORE_UPDATE=off
# No price screen comes up by itself in the middle of a test about something else. Ask's own tests turn it on (ask-stub.mjs).
export PRO_ASK_EVERY=0
# The made-up editor that UsernameUITests signs in as.
export ADMIN_EMAILS=apple-dev-chilieditor@users.chili.invalid
mkdir -p "$UPLOAD_DIR"
here="${0:A:h}"
cd "$1"
# Photos go to a store on this runner, in memory (photo-store-stub.mjs), so one a friend should see really travels. Only this
# copy of the server is pointed at it, and the keys are made up.
export R2_ACCOUNT_ID=test R2_ACCESS_KEY_ID=test R2_SECRET_ACCESS_KEY=test
sed -i '' 's|endpoint: `https://${env.r2AccountId}.r2.cloudflarestorage.com`|endpoint: "http://localhost:8097", forcePathStyle: true|' server/src/lib/r2.ts
grep -q 'localhost:8097' server/src/lib/r2.ts || { echo "The photo store isn't wired in"; exit 1; }
nohup node "$here/photo-store-stub.mjs" 8097 > "$RUNNER_TEMP/photos.log" 2>&1 &
# The same server through a line a test can cut (signal-stub.mjs).
nohup node "$here/signal-stub.mjs" 8096 > "$RUNNER_TEMP/signal.log" 2>&1 &
npm ci --no-audit --no-fund --loglevel=error >/dev/null
cd server
npx prisma generate >/dev/null
# A busy runner can take longer to answer than Prisma waits. Postgres is up by now, so ask again.
for i in {1..6}; do npx prisma migrate deploy >/dev/null && break; [[ $i == 6 ]] && exit 1; sleep 5; done
# Photos on visits work, with a made-up one in place of the store.
cp "$here/r2-stub.mjs" ./r2-stub.mjs
export R2_ACCOUNT_ID=stub R2_ACCESS_KEY_ID=stub R2_SECRET_ACCESS_KEY=stub STUB_PHOTO="$here/../Resources/Assets.xcassets/News/News-plates.imageset/plates.jpg"
nohup node --import tsx --import ./r2-stub.mjs src/index.ts > "$RUNNER_TEMP/server.log" 2>&1 &
for i in {1..60}; do curl -s -m 2 -o /dev/null http://localhost:8099/api/health && {
  # Ask's questions, understood without an AI model (see ask-stub.mjs), at localhost:8098.
  nohup node "$here/ask-stub.mjs" > "$RUNNER_TEMP/ask.log" 2>&1 &
  for j in {1..20}; do curl -s -m 2 -o /dev/null http://localhost:8098/api/health && { echo "Server up"; exit 0 }; sleep 1; done; }; sleep 1; done
tail -30 "$RUNNER_TEMP/server.log"; exit 1
