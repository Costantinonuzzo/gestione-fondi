#!/usr/bin/env bash
# Avvia un PostgreSQL temporaneo, applica stub Supabase + migrazioni + seed
# ed esegue gli scenari di test. Uso: bash strumenti/test_db.sh
set -euo pipefail
RADICE="$(cd "$(dirname "$0")/.." && pwd)"
PGBIN="${PGBIN:-$(ls -d /usr/lib/postgresql/*/bin | sort -V | tail -1)}"
DATI="$(mktemp -d /tmp/fondi-pg-XXXX)"
PORTA="${PORTA:-54329}"
COME=""
if [ "$(id -u)" = "0" ]; then chown postgres "$DATI"; COME="runuser -u postgres --"; fi

$COME "$PGBIN/initdb" -D "$DATI" -U postgres -A trust >/dev/null
$COME "$PGBIN/pg_ctl" -D "$DATI" -o "-p $PORTA -k /tmp -c listen_addresses=''" -l "$DATI/log" start >/dev/null
trap '$COME "$PGBIN/pg_ctl" -D "$DATI" stop -m fast >/dev/null; rm -rf "$DATI"' EXIT

PSQL=(psql -h /tmp -p "$PORTA" -U postgres -v ON_ERROR_STOP=1 -q)
"${PSQL[@]}" -d postgres -c "create database fondi" >/dev/null
"${PSQL[@]}" -d fondi -f "$RADICE/supabase/tests/00_supabase_stub.sql"
for f in "$RADICE"/supabase/migrations/*.sql; do
  echo "Migrazione $(basename "$f")"
  "${PSQL[@]}" -d fondi -f "$f" 2>&1 | grep -v -e 'wal_level is insufficient' -e 'Set wal_level' || true
  [ "${PIPESTATUS[0]}" -eq 0 ] || exit 1
done
"${PSQL[@]}" -d fondi -f "$RADICE/supabase/tests/00_grants_stub.sql"
"${PSQL[@]}" -d fondi -f "$RADICE/supabase/seed/categorie.sql"
for f in "$RADICE"/supabase/tests/[1-9]*.sql; do
  echo "Test $(basename "$f")"
  "${PSQL[@]}" -d fondi -f "$f"
done
