"""Unisce migrazioni e seed in supabase/installazione_completa.sql, da incollare
una sola volta nell'editor SQL di un progetto Supabase nuovo.
Uso: python3 strumenti/genera_installazione.py
"""
from pathlib import Path

RADICE = Path(__file__).resolve().parent.parent
parti = sorted((RADICE / "supabase" / "migrations").glob("*.sql"))
parti.append(RADICE / "supabase" / "seed" / "categorie.sql")
testo = ["-- Generato da strumenti/genera_installazione.py: non modificare a mano.",
         "-- Da eseguire UNA volta su un progetto Supabase vuoto (SQL Editor).", "begin;"]
for p in parti:
    testo.append(f"\n-- ===== {p.relative_to(RADICE)} =====\n")
    testo.append(p.read_text(encoding="utf-8"))
testo.append("commit;")
dest = RADICE / "supabase" / "installazione_completa.sql"
dest.write_text("\n".join(testo) + "\n", encoding="utf-8")
print(f"Scritto {dest.relative_to(RADICE)} ({len(parti)} file)")
