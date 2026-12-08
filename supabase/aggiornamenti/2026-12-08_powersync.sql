-- Da eseguire una volta nell'editor SQL del progetto Supabase gia' installato (8 dicembre 2026).
-- =============================================================================
-- PowerSync: le cancellazioni devono portare la riga intera nel WAL.
-- =============================================================================
do $$
declare t text;
begin
  foreach t in array array[
    'profiles','spaces','space_members','accounts','categories','category_overrides','payees',
    'recurrences','bill_readings','transactions','transaction_splits','tags','transaction_tags',
    'attachments','import_batches','rules','budgets','budget_lines','goals','goal_contributions',
    'insights'
  ] loop
    execute format('alter table public.%I replica identity full', t);
  end loop;
end $$;
