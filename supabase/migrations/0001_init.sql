-- Firma Finans: ilk şema.
-- Supabase Dashboard > SQL Editor'e yapıştırıp bir kez çalıştırın.
--
-- Kurallar:
--  * Para alanları KURUŞ cinsinden bigint (1 TL = 100).
--  * Oranlar ondalık kesir (0.0425 = %4,25).
--  * Her satır sahibine aittir (user_id = auth.uid()); RLS dışında hiçbir
--    erişim yoktur. Oturumsuz (anon) istekler hiçbir tabloya erişemez.
--  * Tam kart numarası, son kullanma tarihi, CVV hiçbir tabloda tutulmaz.

create extension if not exists pgcrypto;

-- ------------------------------------------------------------------ ayarlar
create table public.settings (
  user_id uuid primary key default auth.uid() references auth.users on delete cascade,
  firm_name text not null default '',
  safety_buffer bigint not null default 0 check (safety_buffer >= 0),
  interest_tax_rate numeric(6,4) not null default 0 check (interest_tax_rate between 0 and 1),
  pos_prudence numeric(6,4) not null default 0.1 check (pos_prudence between 0 and 1),
  reminder_days_before int not null default 3 check (reminder_days_before between 0 and 15),
  reminder_hour int not null default 9 check (reminder_hour between 0 and 23),
  updated_at timestamptz not null default now()
);

-- ------------------------------------------------------------------ hesaplar
create table public.accounts (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  name text not null check (length(trim(name)) > 0),
  kind text not null default 'bank' check (kind in ('bank', 'cash')),
  active boolean not null default true,
  created_at timestamptz not null default now()
);

create table public.balance_snapshots (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  account_id uuid not null references public.accounts on delete cascade,
  date date not null,
  balance bigint not null,
  taken_at timestamptz not null default now(),
  created_at timestamptz not null default now()
);

-- ------------------------------------------------------------------ kartlar
create table public.banks (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  name text not null check (length(trim(name)) > 0),
  shared_limit bigint check (shared_limit >= 0),
  created_at timestamptz not null default now()
);

create table public.cards (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  bank_id uuid not null references public.banks on delete restrict,
  name text not null check (length(trim(name)) > 0),
  last4 text check (last4 ~ '^[0-9]{4}$'),
  own_limit bigint check (own_limit >= 0),
  statement_day int not null check (statement_day between 1 and 31),
  due_day int not null check (due_day between 1 and 31),
  min_payment_rate numeric(6,4) not null default 0.2 check (min_payment_rate between 0 and 1),
  monthly_interest_rate numeric(6,4) not null default 0 check (monthly_interest_rate between 0 and 1),
  late_interest_rate numeric(6,4) not null default 0 check (late_interest_rate between 0 and 1),
  expected_monthly_spend bigint not null default 0 check (expected_monthly_spend >= 0),
  pay_account_id uuid references public.accounts on delete set null,
  active boolean not null default true,
  created_at timestamptz not null default now()
);

create table public.card_statements (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  card_id uuid not null references public.cards on delete restrict,
  period date not null check (extract(day from period) = 1),
  statement_date date not null,
  due_date date not null,
  total_amount bigint not null check (total_amount >= 0),
  min_amount bigint not null check (min_amount >= 0 and min_amount <= total_amount),
  created_at timestamptz not null default now(),
  unique (card_id, period)
);

create table public.card_installments (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  card_id uuid not null references public.cards on delete restrict,
  description text not null,
  total_amount bigint not null check (total_amount > 0),
  installment_count int not null check (installment_count between 1 and 60),
  first_period date not null check (extract(day from first_period) = 1),
  created_at timestamptz not null default now()
);

-- ------------------------------------------------------------------ kredi
create table public.loans (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  name text not null,
  bank_name text not null default '',
  monthly_installment bigint not null check (monthly_installment > 0),
  installment_count int not null check (installment_count between 1 and 240),
  first_due_date date not null,
  paid_before_count int not null default 0 check (paid_before_count >= 0),
  account_id uuid references public.accounts on delete set null,
  active boolean not null default true,
  created_at timestamptz not null default now(),
  check (paid_before_count <= installment_count)
);

-- ------------------------------------------------------------------ gelir/gider kalemleri
create table public.categories (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  name text not null,
  direction text not null check (direction in ('in', 'out')),
  created_at timestamptz not null default now()
);

create table public.recurring_items (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  name text not null,
  direction text not null check (direction in ('in', 'out')),
  amount bigint not null check (amount > 0),
  day_of_month int not null check (day_of_month between 1 and 31),
  every_months int not null default 1 check (every_months between 1 and 12),
  start_period date not null check (extract(day from start_period) = 1),
  end_period date check (end_period is null or end_period >= start_period),
  category_id uuid references public.categories on delete set null,
  card_id uuid references public.cards on delete restrict,
  account_id uuid references public.accounts on delete set null,
  active boolean not null default true,
  created_at timestamptz not null default now(),
  check (card_id is null or direction = 'out')
);

create table public.planned_items (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  name text not null,
  direction text not null check (direction in ('in', 'out')),
  amount bigint not null check (amount > 0),
  date date not null,
  category_id uuid references public.categories on delete set null,
  account_id uuid references public.accounts on delete set null,
  created_at timestamptz not null default now()
);

-- ------------------------------------------------------------------ POS
create table public.pos_terminals (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  name text not null,
  bank_name text not null default '',
  account_id uuid not null references public.accounts on delete restrict,
  active boolean not null default true,
  created_at timestamptz not null default now()
);

create table public.pos_plans (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  terminal_id uuid not null references public.pos_terminals on delete cascade,
  name text not null,
  installments int not null default 1 check (installments between 1 and 36),
  commission_rate numeric(6,4) not null check (commission_rate between 0 and 0.3),
  block_days int not null default 1 check (block_days between 0 and 365),
  payout_mode text not null default 'lump' check (payout_mode in ('lump', 'monthly')),
  created_at timestamptz not null default now()
);

create table public.pos_sales (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  plan_id uuid not null references public.pos_plans on delete restrict,
  sale_date date not null,
  gross_amount bigint not null check (gross_amount >= 0),
  commission_rate numeric(6,4) not null check (commission_rate between 0 and 0.3),
  block_days int not null check (block_days between 0 and 365),
  installments int not null check (installments between 1 and 36),
  payout_mode text not null check (payout_mode in ('lump', 'monthly')),
  created_at timestamptz not null default now(),
  unique (plan_id, sale_date)
);

create table public.pos_targets (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  period date not null check (extract(day from period) = 1),
  gross_amount bigint not null check (gross_amount >= 0),
  created_at timestamptz not null default now(),
  unique (user_id, period)
);

-- ------------------------------------------------------------------ gerçekleşen hareketler
create table public.transactions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  date date not null,
  account_id uuid not null references public.accounts on delete restrict,
  direction text not null check (direction in ('in', 'out')),
  amount bigint not null check (amount >= 0),
  category_id uuid references public.categories on delete set null,
  note text not null default '',
  statement_id uuid references public.card_statements on delete restrict,
  loan_id uuid references public.loans on delete restrict,
  loan_installment_no int,
  recurring_id uuid references public.recurring_items on delete restrict,
  recurring_period date,
  planned_id uuid references public.planned_items on delete restrict,
  skipped boolean not null default false,
  created_at timestamptz not null default now(),
  -- En çok bir kaynağa bağlı.
  check (num_nonnulls(statement_id, loan_id, recurring_id, planned_id) <= 1),
  check ((loan_id is null) = (loan_installment_no is null)),
  check ((recurring_id is null) = (recurring_period is null)),
  check (statement_id is null or direction = 'out'),
  check (loan_id is null or direction = 'out')
);

-- Aynı kredi taksiti / düzenli kalem dönemi / planlı kalem iki kez kapatılamaz.
-- (Ekstreler birden çok parçada ödenebildiği için statement_id tekil değildir.)
create unique index transactions_loan_once on public.transactions (loan_id, loan_installment_no) where loan_id is not null;
create unique index transactions_recurring_once on public.transactions (recurring_id, recurring_period) where recurring_id is not null;
create unique index transactions_planned_once on public.transactions (planned_id) where planned_id is not null;
create index transactions_user_date on public.transactions (user_id, date);
create index pos_sales_user_date on public.pos_sales (user_id, sale_date);

-- ------------------------------------------------------------------ güvenlik
do $$
declare t text;
begin
  foreach t in array array[
    'settings', 'accounts', 'balance_snapshots', 'banks', 'cards', 'card_statements',
    'card_installments', 'loans', 'categories', 'recurring_items', 'planned_items',
    'pos_terminals', 'pos_plans', 'pos_sales', 'pos_targets', 'transactions'
  ] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon', t);
    execute format('grant select, insert, update, delete on public.%I to authenticated', t);
    execute format(
      'create policy owner_all on public.%I for all to authenticated '
      'using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()))', t);
  end loop;
end $$;

-- Varsayılan kategoriler uygulamaya ilk girişte otomatik eklenir.
