"""Applica al database di Supabase le migrazioni di supabase/migrations non ancora eseguite.

Prima ogni cambio allo schema andava incollato a mano nell'SQL Editor. Ora lo fa la CI
(workflow "Aggiorna il database") con la Management API di Supabase: serve solo il secret
SUPABASE_ACCESS_TOKEN, gia' usato per pubblicare le funzioni; nessuna password del database.

Le migrazioni eseguite sono scritte in private.migrazioni_applicate. Ognuna gira in una
transazione insieme alla sua riga in quella tabella: o entra tutta o niente.

Prima volta (la tabella non c'e'): le migrazioni fino a BASE erano gia' state eseguite a
mano e vengono solo segnate, tranne quelle in RIPETIBILI, che si rieseguono (scritte per
poter girare due volte) nel caso una fosse stata saltata.

Uso:
  python3 strumenti/aggiorna_database.py            # Supabase (SUPABASE_ACCESS_TOKEN, PROGETTO)
  python3 strumenti/aggiorna_database.py --prova    # dice cosa farebbe, senza scrivere
  python3 strumenti/aggiorna_database.py --psql "psql -h /tmp -p 54329 -U postgres -d fondi"
                                                    # su un PostgreSQL locale (test)
"""
from __future__ import annotations

import json
import os
import shlex
import subprocess
import sys
import urllib.error
import urllib.request
from pathlib import Path

RADICE = Path(__file__).resolve().parent.parent
MIGRAZIONI = RADICE / "supabase" / "migrations"

# ultima migrazione eseguita a mano nell'SQL Editor prima di questo strumento
BASE = "20261212000016"
# migrazioni fino a BASE che si possono rieseguire senza danni: forse saltate a mano
RIPETIBILI = {"20261210000013", "20261211000014", "20261211000015"}

TABELLA = "private.migrazioni_applicate"
CREA_TABELLA = f"""
create schema if not exists private;
create table if not exists {TABELLA} (
  versione   text primary key,
  nome       text not null,
  applicata  timestamptz not null default now()
);
revoke all on {TABELLA} from public;
"""


def versione(f: Path) -> str:
    return f.name.split("_", 1)[0]


def letterale(s: str) -> str:
    return "'" + s.replace("'", "''") + "'"


class ApiSupabase:
    """SQL eseguito con la Management API (POST /v1/projects/{ref}/database/query)."""

    def __init__(self, progetto: str, token: str):
        self.url = f"https://api.supabase.com/v1/projects/{progetto}/database/query"
        self.token = token

    def esegui(self, sql: str) -> list[dict]:
        richiesta = urllib.request.Request(
            self.url,
            # l'API esegue in sola lettura se non si chiede altrimenti
            data=json.dumps({"query": sql, "read_only": False}).encode(),
            method="POST",
            headers={
                "Authorization": f"Bearer {self.token}",
                "Content-Type": "application/json",
                "User-Agent": "gestione-fondi-ci",
            },
        )
        try:
            with urllib.request.urlopen(richiesta, timeout=120) as r:
                testo = r.read().decode()
        except urllib.error.HTTPError as e:
            testo = e.read().decode()[:500]
            if "25006" in testo:
                print("::error::Il token SUPABASE_ACCESS_TOKEN puo' solo leggere il database "
                      "(utente supabase_read_only_user). Creane uno con permesso di scrittura sul "
                      "database in supabase.com > Account > Access Tokens e sostituisci il secret.")
            raise RuntimeError(f"Supabase ha risposto {e.code}: {testo}") from None
        return json.loads(testo) if testo.strip() else []


class Psql:
    """SQL eseguito con psql (database locale dei test)."""

    def __init__(self, comando: str):
        self.comando = shlex.split(comando)

    def esegui(self, sql: str) -> list[dict]:
        r = subprocess.run(
            [*self.comando, "-v", "ON_ERROR_STOP=1", "-q", "-t", "-A", "-F", "\t", "-f", "-"],
            input=sql, text=True, capture_output=True,
        )
        if r.returncode != 0:
            raise RuntimeError(r.stderr.strip())
        # solo la query "versione" dell'elenco serve leggerla: una colonna per riga
        return [{"versione": riga} for riga in r.stdout.split("\n") if riga.strip()]


def applicate(db) -> set[str] | None:
    """Le versioni gia' segnate, o None se la tabella non esiste ancora."""
    esiste = db.esegui(f"select to_regclass('{TABELLA}') is not null as versione")
    if str(esiste[0]["versione"]).lower() not in ("true", "t"):
        return None
    return {r["versione"] for r in db.esegui(f"select versione from {TABELLA} order by 1")}


def piano(files: list[Path], gia: set[str] | None) -> tuple[list[Path], list[Path]]:
    """(da segnare senza eseguire, da eseguire)."""
    if gia is None:
        da_segnare = [f for f in files if versione(f) <= BASE and versione(f) not in RIPETIBILI]
        segnate = {versione(f) for f in da_segnare}
        return da_segnare, [f for f in files if versione(f) not in segnate]
    return [], [f for f in files if versione(f) not in gia]


def main(argv: list[str]) -> int:
    prova = "--prova" in argv
    if "--psql" in argv:
        db = Psql(argv[argv.index("--psql") + 1])
    else:
        token = os.environ.get("SUPABASE_ACCESS_TOKEN", "")
        progetto = os.environ.get("PROGETTO", "")
        if not token or not progetto:
            print("::error::Servono SUPABASE_ACCESS_TOKEN e PROGETTO")
            return 1
        db = ApiSupabase(progetto, token)

    if prova and isinstance(db, ApiSupabase):
        # perche' una scrittura verrebbe rifiutata: database in sola lettura (disco pieno) o token
        stato = db.esegui(
            "select current_setting('default_transaction_read_only') as predefinito, "
            "current_setting('transaction_read_only') as transazione, "
            "pg_size_pretty(pg_database_size(current_database())) as dimensione, current_user as utente"
        )
        print(f"Stato del database: {stato}")
    files = sorted(MIGRAZIONI.glob("*.sql"))
    gia = applicate(db)
    da_segnare, da_eseguire = piano(files, gia)
    if gia is None:
        print(f"Prima volta: {len(da_segnare)} migrazioni gia' eseguite a mano vengono segnate (fino a {BASE}).")
    if not da_eseguire:
        print("Database gia' aggiornato: nessuna migrazione da eseguire.")
    for f in da_eseguire:
        print(f"Da eseguire: {f.name}")
    if prova:
        return 0

    if gia is None:
        valori = ", ".join(f"({letterale(versione(f))}, {letterale(f.name)})" for f in da_segnare)
        db.esegui(CREA_TABELLA + (f"insert into {TABELLA} (versione, nome) values {valori} on conflict do nothing;" if valori else ""))
    for f in da_eseguire:
        sql = f.read_text(encoding="utf-8")
        db.esegui(
            "begin;\n" + sql + "\n;\n"
            f"insert into {TABELLA} (versione, nome) values ({letterale(versione(f))}, {letterale(f.name)});\n"
            "commit;\n"
        )
        print(f"Eseguita: {f.name}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
