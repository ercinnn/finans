-- Firma Finans: kart durumu (bankanın gösterdiği anlık değerler).
-- Supabase Dashboard > SQL Editor'de 0001'den sonra bir kez çalıştırın.
--
-- Her satır, kullanıcının banka uygulamasından baktığı o günkü değerlerdir.
-- Alanların hepsi isteğe bağlıdır (bankanın gösterdiği kadar girilir).
-- Para alanları KURUŞ cinsinden bigint.

create table public.card_snapshots (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  card_id uuid not null references public.cards on delete cascade,
  date date not null,
  available_limit bigint check (available_limit >= 0),
  total_debt bigint check (total_debt >= 0),
  period_spend bigint check (period_spend >= 0),
  pending_auth bigint check (pending_auth >= 0),
  pending_installments bigint check (pending_installments >= 0),
  taken_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  unique (card_id, date)
);

alter table public.card_snapshots enable row level security;
revoke all on public.card_snapshots from anon;
grant select, insert, update, delete on public.card_snapshots to authenticated;
create policy owner_all on public.card_snapshots for all to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
