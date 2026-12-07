-- =============================================================================
-- Viste per saldi, grafici e controlli.
-- security_invoker = true: ogni vista rispetta i permessi di chi la interroga.
-- Le stesse query esistono anche lato app sul database locale (offline).
-- =============================================================================

-- Categorie con la macro-categoria di appartenenza (livello 1)
create view public.v_categorie_albero with (security_invoker = true) as
select c.id,
       c.space_id,
       c.tipo,
       c.livello,
       c.nome,
       c.conta_come_spesa,
       coalesce(nonno.id, padre.id, c.id)       as macro_id,
       coalesce(nonno.nome, padre.nome, c.nome) as macro_nome,
       case c.livello when 3 then padre.id when 2 then c.id end     as categoria_id,
       case c.livello when 3 then padre.nome when 2 then c.nome end as categoria_nome
from public.categories c
left join public.categories padre on padre.id = c.parent_id
left join public.categories nonno on nonno.id = padre.parent_id
where c.deleted_at is null;

-- Saldo di ogni conto: saldo iniziale + movimenti registrati dalla data del saldo iniziale
create view public.v_saldi_conti with (security_invoker = true) as
select a.id   as account_id,
       a.space_id,
       a.nome,
       a.tipo,
       a.valuta,
       a.saldo_iniziale_cent
         + coalesce(sum(t.importo_cent) filter (
             where t.stato = 'registrato' and t.deleted_at is null and t.data >= a.data_saldo_iniziale), 0)
         as saldo_cent,
       coalesce(sum(t.importo_cent) filter (
             where t.stato = 'pianificato' and t.deleted_at is null), 0)
         as pianificato_cent
from public.accounts a
left join public.transactions t on t.account_id = a.id
where a.deleted_at is null
group by a.id;

-- Righe di categoria pronte per i grafici (in euro, con segno del movimento)
create view public.v_righe_categoria with (security_invoker = true) as
select s.id                                   as split_id,
       t.id                                   as transaction_id,
       t.space_id,
       t.account_id,
       t.data,
       date_trunc('month', t.data)::date      as mese,
       t.tipo                                 as tipo_movimento,
       t.pagato_da,
       ca.tipo                                as tipo_categoria,
       ca.conta_come_spesa,
       ca.macro_id,
       ca.macro_nome,
       ca.categoria_id,
       ca.categoria_nome,
       s.category_id                          as sottocategoria_id,
       ca.nome                                as sottocategoria_nome,
       case when t.importo_cent = t.importo_eur_cent then s.importo_cent
            else round(s.importo_cent::numeric * t.importo_eur_cent / t.importo_cent)::bigint
       end                                    as importo_eur_cent
from public.transaction_splits s
join public.transactions t        on t.id = s.transaction_id
join public.v_categorie_albero ca on ca.id = s.category_id
where s.deleted_at is null
  and t.deleted_at is null
  and t.stato = 'registrato'
  and t.tipo <> 'giroconto';

-- Totali mensili per categoria (spesa netta positiva, entrata positiva)
create view public.v_totali_mensili_categoria with (security_invoker = true) as
select space_id,
       mese,
       tipo_categoria,
       macro_id,
       macro_nome,
       categoria_id,
       categoria_nome,
       sottocategoria_id,
       sottocategoria_nome,
       case when tipo_categoria = 'spesa' then -sum(importo_eur_cent)
            else sum(importo_eur_cent) end as totale_cent,
       count(*)                            as movimenti
from public.v_righe_categoria
where conta_come_spesa
group by space_id, mese, tipo_categoria, macro_id, macro_nome,
         categoria_id, categoria_nome, sottocategoria_id, sottocategoria_nome;

-- Entrate, uscite e risparmio per mese
create view public.v_flusso_mensile with (security_invoker = true) as
select space_id,
       mese,
       coalesce(sum(importo_eur_cent) filter (where tipo_categoria = 'entrata'), 0)  as entrate_cent,
       coalesce(-sum(importo_eur_cent) filter (where tipo_categoria = 'spesa'), 0)   as uscite_cent,
       coalesce(sum(importo_eur_cent) filter (where tipo_categoria = 'entrata'), 0)
         + coalesce(sum(importo_eur_cent) filter (where tipo_categoria = 'spesa'), 0) as risparmio_netto_cent
from public.v_righe_categoria
where conta_come_spesa
group by space_id, mese;

-- Controllo: movimenti senza categoria o con split che non tornano al centesimo
create view public.v_controllo_split with (security_invoker = true) as
select t.id as transaction_id,
       t.space_id,
       t.data,
       t.descrizione,
       t.importo_cent,
       coalesce(sum(s.importo_cent), 0) as somma_split_cent,
       count(s.id)                      as righe
from public.transactions t
left join public.transaction_splits s on s.transaction_id = t.id and s.deleted_at is null
where t.deleted_at is null and t.tipo <> 'giroconto'
group by t.id
having count(s.id) = 0 or coalesce(sum(s.importo_cent), 0) <> t.importo_cent;

-- Prossime scadenze (60 giorni)
create view public.v_prossime_scadenze with (security_invoker = true) as
select r.id as recurrence_id,
       r.space_id,
       r.tipo,
       r.nome,
       r.prossima_data,
       r.importo_cent,
       r.importo_stimato,
       r.giorni_preavviso,
       r.prossima_data - current_date as giorni_mancanti
from public.recurrences r
where r.deleted_at is null
  and r.attiva
  and r.prossima_data between current_date and current_date + 60;

-- Avanzamento obiettivi con contributi per persona
create view public.v_obiettivi with (security_invoker = true) as
select g.id as goal_id,
       g.space_id,
       g.nome,
       g.importo_obiettivo_cent,
       g.scadenza,
       coalesce((select sum(gc.importo_cent) from public.goal_contributions gc
                 where gc.goal_id = g.id and gc.deleted_at is null), 0) as versato_cent,
       coalesce((select jsonb_object_agg(x.user_id, x.tot)
                 from (select gc.user_id, sum(gc.importo_cent) as tot
                       from public.goal_contributions gc
                       where gc.goal_id = g.id and gc.deleted_at is null and gc.user_id is not null
                       group by gc.user_id) x), '{}'::jsonb) as versato_per_persona
from public.goals g
where g.deleted_at is null;
