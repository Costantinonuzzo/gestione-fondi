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

# Aggiornamento automatico del database (strumenti/aggiorna_database.py): un database
# fermo all'ultima migrazione eseguita a mano riceve le nuove, una volta sola.
echo "Prova di aggiorna_database.py"
"${PSQL[@]}" -d postgres -c "create database fondi_ci" >/dev/null
"${PSQL[@]}" -d fondi_ci -f "$RADICE/supabase/tests/00_supabase_stub.sql"
BASE=$(python3 -B -c "import sys; sys.path.insert(0, '$RADICE/strumenti'); import aggiorna_database as a; print(a.BASE)")
for f in "$RADICE"/supabase/migrations/*.sql; do
  v=$(basename "$f" | cut -d_ -f1)
  [[ "$v" > "$BASE" ]] && continue
  "${PSQL[@]}" -d fondi_ci -f "$f" 2>&1 | grep -v -e 'wal_level is insufficient' -e 'Set wal_level' || true
done
COMANDO="psql -h /tmp -p $PORTA -U postgres -d fondi_ci"
if [ -n "$COME" ]; then COMANDO="runuser -u postgres -- $COMANDO"; fi
python3 -B "$RADICE/strumenti/aggiorna_database.py" --psql "$COMANDO" | tee /tmp/aggiorna_1.txt
python3 -B "$RADICE/strumenti/aggiorna_database.py" --psql "$COMANDO" | tee /tmp/aggiorna_2.txt
grep -q "Prima volta" /tmp/aggiorna_1.txt
grep -q "Eseguita: 20261211000015" /tmp/aggiorna_1.txt
grep -q "Database gia' aggiornato" /tmp/aggiorna_2.txt
TOTALE=$(ls "$RADICE"/supabase/migrations/*.sql | wc -l)
SEGNATE=$("${PSQL[@]}" -d fondi_ci -t -A -c "select count(*) from private.migrazioni_applicate")
[ "$TOTALE" = "$SEGNATE" ] || { echo "migrazioni segnate $SEGNATE invece di $TOTALE"; exit 1; }
"${PSQL[@]}" -d fondi_ci -t -A -c "select to_regprocedure('public.elimina_dati_account(uuid)') is not null" | grep -q t
echo "Aggiornamento del database: tutti i controlli superati."
