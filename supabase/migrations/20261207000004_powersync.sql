-- =============================================================================
-- Pubblicazione per PowerSync (replica logica verso i dispositivi).
-- Nel progetto Supabase va creato anche l'utente di replica indicato nella
-- guida PowerSync; qui solo la pubblicazione delle tabelle da sincronizzare.
-- =============================================================================
create publication powersync for table
  public.profiles, public.spaces, public.space_members,
  public.accounts, public.categories, public.category_overrides, public.payees,
  public.recurrences, public.bill_readings,
  public.transactions, public.transaction_splits, public.tags, public.transaction_tags,
  public.attachments, public.import_batches, public.rules,
  public.budgets, public.budget_lines, public.goals, public.goal_contributions,
  public.insights, public.exchange_rates;
