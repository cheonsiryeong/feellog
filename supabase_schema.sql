-- feellog Supabase Auth / Coupon MVP schema
-- Supabase SQL Editor에서 전체 실행하세요.

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  email text,
  provider text,
  is_unlimited boolean not null default false,
  coupon_code text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.coupons (
  code text primary key,
  is_active boolean not null default true,
  benefit text not null default 'unlimited',
  used_by uuid references auth.users(id) on delete set null,
  used_at timestamptz,
  created_at timestamptz not null default now()
);

create table if not exists public.view_logs (
  id bigserial primary key,
  user_id uuid references auth.users(id) on delete cascade,
  viewed_date date not null default current_date,
  count integer not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(user_id, viewed_date)
);

alter table public.profiles enable row level security;
alter table public.coupons enable row level security;
alter table public.view_logs enable row level security;

-- 이미 같은 이름의 policy가 있으면 에러가 날 수 있어 먼저 지웁니다.
drop policy if exists "profiles_select_own" on public.profiles;
drop policy if exists "profiles_insert_own" on public.profiles;
drop policy if exists "view_logs_select_own" on public.view_logs;
drop policy if exists "view_logs_insert_own" on public.view_logs;
drop policy if exists "view_logs_update_own" on public.view_logs;

create policy "profiles_select_own"
on public.profiles for select
to authenticated
using (auth.uid() = id);

create policy "profiles_insert_own"
on public.profiles for insert
to authenticated
with check (auth.uid() = id and is_unlimited = false);

create policy "view_logs_select_own"
on public.view_logs for select
to authenticated
using (auth.uid() = user_id);

create policy "view_logs_insert_own"
on public.view_logs for insert
to authenticated
with check (auth.uid() = user_id);

create policy "view_logs_update_own"
on public.view_logs for update
to authenticated
using (auth.uid() = user_id)
with check (auth.uid() = user_id);

create or replace function public.redeem_coupon(p_code text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_code text := upper(trim(p_code));
  v_coupon public.coupons%rowtype;
  v_email text;
  v_provider text;
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'message', '로그인이 필요합니다. 먼저 로그인한 뒤 쿠폰을 적용해주세요.');
  end if;

  select * into v_coupon
  from public.coupons
  where code = v_code and is_active = true
  for update;

  if not found then
    return jsonb_build_object('ok', false, 'message', '등록되지 않았거나 비활성화된 쿠폰입니다.');
  end if;

  if v_coupon.used_by is not null and v_coupon.used_by <> v_uid then
    return jsonb_build_object('ok', false, 'message', '이미 다른 계정에서 사용된 쿠폰입니다.');
  end if;

  select email, raw_app_meta_data->>'provider'
  into v_email, v_provider
  from auth.users
  where id = v_uid;

  update public.coupons
  set used_by = coalesce(used_by, v_uid),
      used_at = coalesce(used_at, now())
  where code = v_code;

  insert into public.profiles (id, email, provider, is_unlimited, coupon_code, updated_at)
  values (v_uid, coalesce(v_email, ''), coalesce(v_provider, 'email'), true, v_code, now())
  on conflict (id) do update
  set is_unlimited = true,
      coupon_code = excluded.coupon_code,
      email = coalesce(excluded.email, public.profiles.email),
      provider = coalesce(excluded.provider, public.profiles.provider),
      updated_at = now();

  return jsonb_build_object('ok', true, 'message', '쿠폰이 적용되었어요. 이제 오늘의 글귀를 제한 없이 볼 수 있어요.');
end;
$$;

grant execute on function public.redeem_coupon(text) to authenticated;

-- 테스트용 쿠폰. 실제 배포 전 원하는 코드로 바꾸거나 추가하세요.
insert into public.coupons (code, benefit) values
  ('FEELLOG-FREE', 'unlimited'),
  ('FEELLOG-SUPPORTER', 'unlimited'),
  ('BOOKTER', 'unlimited'),
  ('THANKYOU', 'unlimited')
on conflict (code) do nothing;
