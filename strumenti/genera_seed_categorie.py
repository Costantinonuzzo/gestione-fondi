"""Genera supabase/seed/categorie.sql da tassonomia/categorie.json.

Gli id sono UUID v5 derivati dalla chiave della categoria, quindi restano
identici in ogni ambiente e l'app puo' riferirsi a una categoria di sistema
anche offline. Uso: python3 strumenti/genera_seed_categorie.py
"""
import json
import re
import sys
import unicodedata
import uuid
from pathlib import Path

RADICE = Path(__file__).resolve().parent.parent
NAMESPACE = uuid.UUID("6f1c2b3a-9d4e-4f5a-8b7c-1d2e3f4a5b6c")


def slug(testo: str) -> str:
    t = unicodedata.normalize("NFKD", testo).encode("ascii", "ignore").decode()
    t = re.sub(r"[^a-zA-Z0-9]+", "_", t.lower()).strip("_")
    return t


def q(valore):
    if valore is None:
        return "null"
    if isinstance(valore, bool):
        return "true" if valore else "false"
    if isinstance(valore, int):
        return str(valore)
    return "'" + str(valore).replace("'", "''") + "'"


def righe(tassonomia):
    for tipo, chiave_tipo in (("spesa", "spese"), ("entrata", "entrate")):
        for i, macro in enumerate(tassonomia[chiave_tipo]):
            k1 = f"{tipo}.{macro['key']}"
            conta1 = macro.get("conta_come_spesa", True)
            yield dict(chiave=k1, parent=None, livello=1, tipo=tipo, nome=macro["nome"],
                       natura=None, necessita=None, conta=conta1, rif730=None,
                       icona=macro.get("icona"), colore=macro.get("colore"), ordine=i)
            for j, cat in enumerate(macro["categorie"]):
                k2 = f"{k1}.{cat['key']}"
                conta2 = cat.get("conta_come_spesa", conta1)
                yield dict(chiave=k2, parent=k1, livello=2, tipo=tipo, nome=cat["nome"],
                           natura=cat.get("natura"), necessita=cat.get("necessita"),
                           conta=conta2, rif730=cat.get("rif730"),
                           icona=None, colore=macro.get("colore"), ordine=j)
                visti = set()
                for k, sotto in enumerate(cat["sotto"]):
                    s = {"nome": sotto} if isinstance(sotto, str) else sotto
                    k3 = f"{k2}.{slug(s['nome'])}"
                    if k3 in visti:
                        sys.exit(f"Chiave duplicata: {k3}")
                    visti.add(k3)
                    yield dict(chiave=k3, parent=k2, livello=3, tipo=tipo, nome=s["nome"],
                               natura=s.get("natura", cat.get("natura")),
                               necessita=s.get("necessita", cat.get("necessita")),
                               conta=s.get("conta_come_spesa", conta2),
                               rif730=s.get("rif730", cat.get("rif730")),
                               icona=None, colore=macro.get("colore"), ordine=k)


def spostate(tassonomia, chiavi):
    """Categorie tolte o spostate: movimenti, regole, scadenze, budget, beneficiari
    e categorie personali passano alla nuova, poi la vecchia viene cancellata.
    Rieseguire il file non cambia nulla."""
    mappa = tassonomia.get("spostate", {})
    for vecchia, nuova in mappa.items():
        if vecchia in chiavi:
            sys.exit(f"La categoria spostata esiste ancora: {vecchia}")
        if nuova not in chiavi:
            sys.exit(f"Destinazione inesistente per {vecchia}: {nuova}")
    if not mappa:
        return []
    coppie = ",\n".join(
        f"    ({q(str(uuid.uuid5(NAMESPACE, v)))}::uuid, {q(str(uuid.uuid5(NAMESPACE, n)))}::uuid)"
        for v, n in mappa.items()
    )
    return [
        "",
        "-- Categorie tolte o spostate (\"spostate\" in tassonomia/categorie.json): quello che le usa",
        "-- passa alla nuova, poi la vecchia viene cancellata.",
        "do $$",
        "declare m record;",
        "begin",
        "  for m in select * from (values",
        coppie,
        "  ) as v (vecchia, nuova) loop",
        "    update public.transaction_splits set category_id = m.nuova where category_id = m.vecchia;",
        "    update public.recurrences set category_id = m.nuova where category_id = m.vecchia;",
        "    update public.payees set categoria_predefinita = m.nuova where categoria_predefinita = m.vecchia;",
        "    update public.budget_lines b set category_id = m.nuova where b.category_id = m.vecchia",
        "      and not exists (select 1 from public.budget_lines x",
        "                      where x.budget_id = b.budget_id and x.category_id = m.nuova);",
        "    update public.rules set azioni = jsonb_set(azioni, '{category_id}', to_jsonb(m.nuova::text))",
        "      where azioni ->> 'category_id' = m.vecchia::text;",
        "    update public.categories set parent_id = m.nuova where parent_id = m.vecchia and space_id is not null;",
        "    update public.categories set deleted_at = now() where id = m.vecchia and deleted_at is null;",
        "  end loop;",
        "end $$;",
    ]


def main():
    tassonomia = json.loads((RADICE / "tassonomia" / "categorie.json").read_text(encoding="utf-8"))
    out = [
        "-- Generato da strumenti/genera_seed_categorie.py: non modificare a mano.",
        f"-- Versione tassonomia: {tassonomia['versione']}",
        "insert into public.categories (id, space_id, parent_id, chiave, livello, tipo, nome, natura,",
        "  necessita, conta_come_spesa, rif_730, icona, colore, ordine) values",
    ]
    valori = []
    conteggio = {1: 0, 2: 0, 3: 0}
    for r in righe(tassonomia):
        conteggio[r["livello"]] += 1
        id_ = uuid.uuid5(NAMESPACE, r["chiave"])
        parent = uuid.uuid5(NAMESPACE, r["parent"]) if r["parent"] else None
        valori.append("  (" + ", ".join([
            q(str(id_)), "null", q(str(parent) if parent else None), q(r["chiave"]), q(r["livello"]),
            q(r["tipo"]), q(r["nome"]), q(r["natura"]), q(r["necessita"]), q(r["conta"]),
            q(r["rif730"]), q(r["icona"]), q(r["colore"]), q(r["ordine"]),
        ]) + ")")
    out.append(",\n".join(valori))
    out.append("on conflict (chiave) do update set nome = excluded.nome, natura = excluded.natura,")
    out.append("  necessita = excluded.necessita, conta_come_spesa = excluded.conta_come_spesa,")
    out.append("  rif_730 = excluded.rif_730, icona = excluded.icona, colore = excluded.colore,")
    out.append("  ordine = excluded.ordine;")
    out.extend(spostate(tassonomia, {r["chiave"] for r in righe(tassonomia)}))
    dest = RADICE / "supabase" / "seed" / "categorie.sql"
    dest.write_text("\n".join(out) + "\n", encoding="utf-8")
    print(f"Scritto {dest.relative_to(RADICE)}: {conteggio[1]} macro, {conteggio[2]} categorie, "
          f"{conteggio[3]} sottocategorie")


if __name__ == "__main__":
    main()
