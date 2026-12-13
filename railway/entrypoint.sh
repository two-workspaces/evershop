#!/bin/sh
# Railway wrapper for the official evershop/evershop image. In order:
#   1. too little memory, a missing secret or a bad address -> notice page, nothing started
#   2. media, public files and config/ on the volume, so uploads and settings survive redeploys
#   3. wait for Postgres; wrong password, missing database or no answer -> notice page,
#      retried every 15 s, so the store starts by itself once the database answers
#   4. empty database: ADMIN_EMAIL / ADMIN_PASSWORD must be usable before anything is created
#   5. `evershop start` (runs the migrations itself), then the first admin is created from the
#      variables while the admin table is still empty (never touches an existing admin)
#   6. if EverShop stops (it does when Postgres restarts), a notice page says so and it is
#      started again once the database answers
# The notice page answers 200 on every path, so the deploy stays green and shows the reason.
set -u
R=/usr/local/share/railway
NOTICE=/tmp/railway-notice.txt
MIN_MB="${EVERSHOP_MIN_MEMORY_MB:-400}"
DB_WAIT_SEC="${DB_WAIT_SEC:-120}"
export PORT="${PORT:-3000}"
export NODE_ENV=production
cd /app || exit 1

log() { echo "[railway] $*"; }
notice_pid=""
app_pid=""

show_notice() { # title, body (paragraphs separated by blank lines)
  printf '%s\n%s\n' "$1" "$2" > "$NOTICE"
  if [ -z "$notice_pid" ] || ! kill -0 "$notice_pid" 2>/dev/null; then
    node "$R/notice.mjs" "$NOTICE" &
    notice_pid=$!
  fi
}
stop_notice() {
  if [ -n "$notice_pid" ]; then
    kill "$notice_pid" 2>/dev/null; wait "$notice_pid" 2>/dev/null; notice_pid=""
  fi
}
stop_all() {
  [ -n "$app_pid" ] && kill -TERM "$app_pid" 2>/dev/null
  stop_notice
  # EverShop's event and cron workers are child processes of the web process.
  pkill -TERM -f '@evershop/evershop/dist/lib/(event|cronjob)/' 2>/dev/null
  [ -n "$app_pid" ] && wait "$app_pid" 2>/dev/null
  exit 0
}
trap stop_all TERM INT

hold() { # title, body: show the notice until the next deploy
  log "$1"
  printf '%s\n' "$2" | sed '/^$/d; s/^/[railway]   /'
  show_notice "$1" "$2"
  while :; do sleep 3600 & wait $!; done
}

# 1. Memory. EverShop runs three Node processes (web, events, cron).
lim=$(cat /sys/fs/cgroup/memory.max 2>/dev/null || echo max)
if [ "$lim" != max ] && [ "$lim" -lt $((MIN_MB * 1024 * 1024)) ]; then
  hold "EverShop needs more memory" "This service has $((lim / 1024 / 1024)) MB. EverShop runs three Node.js processes (the store, its event worker and its scheduler) and needs at least ${MIN_MB} MB.

Raise the memory limit of this service in Railway (Settings, Resources) and redeploy."
fi

missing=""
for v in DB_HOST DB_NAME DB_USER DB_PASSWORD; do
  eval "val=\${$v:-}"; [ -n "$val" ] || missing="$missing $v"
done
for v in COOKIE_SECRET JWT_ADMIN_SECRET JWT_ADMIN_REFRESH_SECRET JWT_CUSTOMER_SECRET JWT_CUSTOMER_REFRESH_SECRET; do
  eval "val=\${$v:-}"; [ "${#val}" -ge 16 ] || missing="$missing $v"
done
if [ -n "$missing" ]; then
  hold "EverShop is missing a setting" "These variables are empty or shorter than 16 characters:$missing

The database ones come from the bundled Postgres service (\`\${{Postgres.PGHOST}}\` and so on). The secrets sign sign-in sessions and tokens: give each a long random value, for example \`\${{secret(64)}}\`, and redeploy."
fi

if [ -n "${EVERSHOP_HOME_URL:-}" ]; then
  if ! node -e 'const u=new URL(process.argv[1]); if(!/^https?:$/.test(u.protocol)||!u.hostname) process.exit(1)' "$EVERSHOP_HOME_URL" 2>/dev/null; then
    hold "EverShop's address is not a web address" "EVERSHOP_HOME_URL is \`$EVERSHOP_HOME_URL\`. It must be the full address of the store, such as \`https://shop.example.com\`. With the Railway domain it is \`https://\${{RAILWAY_PUBLIC_DOMAIN}}\`; if the service has no public domain, generate one under Settings, Networking.

Fix the variable and redeploy."
  fi
fi

# 2. Volume: uploads (media/), files served from the site root (public/, sitemap included)
#    and config/ (EverShop's own config files) live on it.
DATA="${RAILWAY_VOLUME_MOUNT_PATH:-/data}"
if mkdir -p "$DATA/media" "$DATA/public" "$DATA/config" 2>/dev/null; then
  for d in media public config; do
    if [ ! -L "/app/$d" ]; then rm -rf "/app/$d"; ln -s "$DATA/$d" "/app/$d"; fi
  done
  [ -f "$DATA/config/default.json" ] || echo '{}' > "$DATA/config/default.json"
  [ -f "$DATA/config/production.json" ] || echo '{}' > "$DATA/config/production.json"
  # Rewritten every boot: the session cookie secret comes from the COOKIE_SECRET variable
  # (EverShop's built-in fallback is the public string "keyboard cat").
  cat > "$DATA/config/custom-environment-variables.json" <<'JSON'
{ "system": { "session": { "cookieSecret": "COOKIE_SECRET" } } }
JSON
else
  log "warning: $DATA is not writable; uploads will be lost on the next deploy (attach a volume at $DATA)"
fi

# 3. Database.
waited=0
while :; do
  res=$(node "$R/check.mjs" 2>&1); rc=$?
  [ $rc -eq 0 ] && break
  detail=${res#*detail=}
  case $rc in
    10) show_notice "EverShop can't sign in to its database" "Postgres refused the user \`${DB_USER}\`: ${detail}

DB_USER and DB_PASSWORD on this service must match the Postgres service. With the bundled Postgres they are \`\${{Postgres.PGUSER}}\` and \`\${{Postgres.PGPASSWORD}}\`. Fix them and redeploy; this page retries every 15 seconds." ;;
    11) show_notice "EverShop's database doesn't exist" "Postgres has no database called \`${DB_NAME}\`: ${detail}

Set DB_NAME to \`\${{Postgres.PGDATABASE}}\` (or create the database) and redeploy. This page retries every 15 seconds." ;;
    12) if [ "$waited" -ge "$DB_WAIT_SEC" ]; then
          show_notice "EverShop is waiting for its database" "Postgres at \`${DB_HOST}:${DB_PORT:-5432}\` hasn't answered for ${waited} seconds (${detail}).

Check that the Postgres service is running and that DB_HOST is \`\${{Postgres.PGHOST}}\`. The store starts by itself as soon as the database answers."
        fi ;;
    *)  show_notice "EverShop can't use its database" "${detail}

This page retries every 15 seconds." ;;
  esac
  log "database not ready ($rc): $detail"
  sleep 15 & wait $!
  waited=$((waited + 15))
done
stop_notice
admins=$(echo "$res" | sed -n 's/.* admins=\([0-9-]*\).*/\1/p')
log "database ready, admin accounts: ${admins:-?}"

# 4. First admin: required while the database has none.
need_admin=0
if [ "${admins:-0}" = 0 ]; then
  need_admin=1
  email=$(printf '%s' "${ADMIN_EMAIL:-}" | tr -d ' ')
  if ! printf '%s' "$email" | grep -Eq '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$'; then
    hold "EverShop needs an admin email" "The database has no admin account yet, and ADMIN_EMAIL (\`${ADMIN_EMAIL:-}\`) is not an email address. Nothing has been created.

Set ADMIN_EMAIL to the address you will sign in with and redeploy."
  fi
  pw="${ADMIN_PASSWORD:-}"
  if [ "${#pw}" -lt 12 ]; then
    hold "EverShop needs a longer admin password" "The database has no admin account yet, and ADMIN_PASSWORD is shorter than 12 characters. Nothing has been created.

Set ADMIN_PASSWORD to 12 or more characters (the template generates one) and redeploy."
  fi
fi

# 5 + 6. Run EverShop; restart it with a notice in between if it stops.
start_app() {
  log "starting EverShop"
  node /app/node_modules/@evershop/evershop/dist/bin/evershop.js start &
  app_pid=$!
}
seed_admin() { # once the store answers, its migrations are done and admin_user exists
  i=0
  while kill -0 "$app_pid" 2>/dev/null && [ $i -lt 600 ]; do
    if wget -q -T 5 -O /dev/null "http://127.0.0.1:$PORT/admin/login" 2>/dev/null; then
      node "$R/seed-admin.mjs" && need_admin=0
      return
    fi
    sleep 2; i=$((i + 2))
  done
}
while :; do
  started=$(date +%s)
  start_app
  [ "$need_admin" = 1 ] && seed_admin
  wait "$app_pid"; rc=$?
  app_pid=""
  pkill -TERM -f '@evershop/evershop/dist/lib/(event|cronjob)/' 2>/dev/null
  # EverShop exits when Postgres restarts under it ("Connection terminated unexpectedly").
  # After a long run, start again as soon as the database answers; if it keeps stopping
  # soon after starting, wait 30 s between attempts.
  delay=30; [ $(( $(date +%s) - started )) -ge 120 ] && delay=5
  why="It exited with code $rc."
  [ "$rc" = 137 ] && why="It was killed (code 137), most likely for running out of memory. Give the service more memory in Settings, Resources."
  show_notice "EverShop stopped" "$why The reason is in this service's Deploy Logs, just above the line \"[railway] EverShop stopped\".

It is started again as soon as its database answers."
  log "EverShop stopped (code $rc); starting it again in ${delay} s, once the database answers"
  sleep "$delay" & wait $!
  until node "$R/check.mjs" >/dev/null 2>&1; do sleep 5 & wait $!; done
  stop_notice
done
