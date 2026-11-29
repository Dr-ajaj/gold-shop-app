-- Dar Dahab: core schema (one project per shop; shop_id kept for future-proofing)
create schema if not exists private;

create table public.shops (
  id uuid primary key default gen_random_uuid(),
  name_ar text not null,
  customer_no integer not null unique,
  created_at timestamptz not null default now()
);

create table public.members (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references public.shops(id) on delete cascade,
  user_id uuid references auth.users(id) on delete set null,
  email text not null,
  role text not null check (role in ('owner','manager','sales','viewer')),
  active boolean not null default true,
  added_by uuid,
  created_at timestamptz not null default now()
);
create unique index members_shop_email_uq on public.members (shop_id, lower(email));
create unique index members_shop_user_uq on public.members (shop_id, user_id) where user_id is not null;
create index members_user_idx on public.members (user_id) where user_id is not null;

create table public.customers (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references public.shops(id) on delete cascade,
  name text not null,
  phone text,
  notes text,
  created_by uuid,
  created_at timestamptz not null default now(),
  unique (id, shop_id)
);
create index customers_shop_idx on public.customers (shop_id);

create table public.sales (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references public.shops(id) on delete cascade,
  date date not null default current_date,
  karat integer not null check (karat between 1 and 24),
  price numeric not null check (price >= 0),          -- USD per gram
  weight numeric not null check (weight >= 0),         -- grams
  received_usd numeric not null default 0,
  fee numeric not null default 0 check (fee >= 0),
  note text,
  customer_id uuid,
  debt_usd numeric not null default 0 check (debt_usd >= 0),
  created_by uuid,
  created_at timestamptz not null default now(),
  updated_by uuid,
  updated_at timestamptz,
  deleted_at timestamptz,
  unique (id, shop_id),
  foreign key (customer_id, shop_id) references public.customers (id, shop_id)
);
create index sales_shop_date_idx on public.sales (shop_id, date) where deleted_at is null;
create index sales_customer_idx on public.sales (customer_id, shop_id);
create index sales_created_by_idx on public.sales (shop_id, created_by, created_at);

create table public.sale_payments (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references public.shops(id) on delete cascade,
  sale_id uuid not null,
  method text not null check (method in ('cash','shamcash','card')),
  currency text not null check (currency in ('USD','SYP')),
  amount numeric not null,
  rate numeric check (rate is null or rate > 0),       -- SYP per USD used
  is_change boolean not null default false,
  foreign key (sale_id, shop_id) references public.sales (id, shop_id) on delete cascade
);
create index sale_payments_sale_idx on public.sale_payments (sale_id, shop_id);
create index sale_payments_shop_idx on public.sale_payments (shop_id);

create table public.purchases (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references public.shops(id) on delete cascade,
  date date not null default current_date,
  karat integer not null check (karat between 1 and 24),
  price numeric not null check (price >= 0),
  weight numeric not null check (weight >= 0),
  total numeric not null,
  created_by uuid,
  created_at timestamptz not null default now(),
  updated_by uuid,
  updated_at timestamptz,
  deleted_at timestamptz
);
create index purchases_shop_date_idx on public.purchases (shop_id, date) where deleted_at is null;

create table public.debt_payments (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references public.shops(id) on delete cascade,
  customer_id uuid not null,
  sale_id uuid,
  amount_usd numeric not null check (amount_usd > 0),
  paid_at timestamptz not null default now(),
  note text,
  created_by uuid,
  foreign key (customer_id, shop_id) references public.customers (id, shop_id),
  foreign key (sale_id, shop_id) references public.sales (id, shop_id)
);
create index debt_payments_customer_idx on public.debt_payments (customer_id, shop_id);
create index debt_payments_sale_idx on public.debt_payments (sale_id, shop_id);
create index debt_payments_shop_idx on public.debt_payments (shop_id);

create table public.expenses (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references public.shops(id) on delete cascade,
  date date not null default current_date,
  category text not null,
  amount_usd numeric not null check (amount_usd >= 0),
  note text,
  created_by uuid,
  created_at timestamptz not null default now()
);
create index expenses_shop_date_idx on public.expenses (shop_id, date);

create table public.cash_closes (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references public.shops(id) on delete cascade,
  date date not null default current_date,
  expected jsonb not null default '{}'::jsonb,
  counted jsonb not null default '{}'::jsonb,
  note text,
  closed_by uuid,
  created_at timestamptz not null default now()
);
create index cash_closes_shop_date_idx on public.cash_closes (shop_id, date);

create table public.stock_opening (
  shop_id uuid not null references public.shops(id) on delete cascade,
  karat integer not null check (karat between 1 and 24),
  grams numeric not null default 0 check (grams >= 0),
  primary key (shop_id, karat)
);

create table public.price_snapshots (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references public.shops(id) on delete cascade,
  taken_at timestamptz not null default now(),
  source text not null check (source in ('sp_today','telegram','manual')),
  gold jsonb not null default '{}'::jsonb,   -- {"21":{"usd_buy":..,"usd_sell":..}, ...}
  usd_buy numeric,
  usd_sell numeric
);
create index price_snapshots_shop_idx on public.price_snapshots (shop_id, taken_at desc);

create table public.activity_log (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references public.shops(id) on delete cascade,
  user_id uuid,
  email text,
  action text not null check (action in ('add','edit','delete','login','logout')),
  entity text,
  entity_id uuid,
  details jsonb,
  at timestamptz not null default now()
);
create index activity_log_shop_at_idx on public.activity_log (shop_id, at desc);

create table public.shop_settings (
  shop_id uuid not null references public.shops(id) on delete cascade,
  key text not null,
  value jsonb,
  primary key (shop_id, key)
);
