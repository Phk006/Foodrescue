create extension if not exists pgcrypto;

create type public.user_role as enum ('donor', 'ngo', 'volunteer', 'admin');
create type public.verification_status as enum ('pending', 'verified', 'rejected');
create type public.donation_status as enum ('published', 'partially_allocated', 'allocated', 'picked_up', 'delivered', 'cancelled', 'expired');

create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  display_name text not null check (length(trim(display_name)) between 1 and 100),
  role public.user_role not null,
  created_at timestamptz not null default now()
);
create table public.organizations (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references public.profiles(id),
  name text not null check (length(trim(name)) between 2 and 160),
  kind public.user_role not null check (kind in ('donor','ngo')),
  verification public.verification_status not null default 'pending',
  address text not null,
  latitude double precision check (latitude between -90 and 90),
  longitude double precision check (longitude between -180 and 180),
  created_at timestamptz not null default now()
);
create table public.donations (
  id uuid primary key default gen_random_uuid(),
  donor_organization_id uuid not null references public.organizations(id),
  title text not null check (length(trim(title)) between 3 and 160),
  description text not null default '',
  meal_count integer not null check (meal_count between 1 and 100000),
  allergens text[] not null default '{}',
  prepared_at timestamptz not null,
  available_until timestamptz not null,
  safety_declared boolean not null default false,
  status public.donation_status not null default 'published',
  is_demo boolean not null default false,
  created_at timestamptz not null default now(),
  check (available_until > prepared_at)
);
create table public.allocations (
  id uuid primary key default gen_random_uuid(),
  donation_id uuid not null references public.donations(id),
  ngo_organization_id uuid not null references public.organizations(id),
  meal_count integer not null check (meal_count > 0),
  status text not null default 'accepted' check (status in ('accepted','picked_up','delivered','cancelled')),
  created_at timestamptz not null default now(),
  unique (donation_id, ngo_organization_id)
);
create table public.volunteer_assignments (
  id uuid primary key default gen_random_uuid(),
  allocation_id uuid not null unique references public.allocations(id),
  volunteer_id uuid not null references public.profiles(id),
  status text not null default 'assigned' check (status in ('assigned','accepted','picked_up','delivered')),
  pickup_at timestamptz,
  delivered_at timestamptz,
  proof_path text,
  created_at timestamptz not null default now()
);
create table public.activity_log (
  id bigint generated always as identity primary key,
  actor_id uuid references public.profiles(id),
  entity_type text not null,
  entity_id uuid not null,
  action text not null,
  details jsonb not null default '{}',
  created_at timestamptz not null default now()
);
create table public.notifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id),
  kind text not null,
  payload jsonb not null default '{}',
  read_at timestamptz,
  created_at timestamptz not null default now()
);

create function public.current_role() returns public.user_role language sql stable security definer set search_path = '' as $$ select role from public.profiles where id = (select auth.uid()) $$;
alter table public.profiles enable row level security;
alter table public.organizations enable row level security;
alter table public.donations enable row level security;
alter table public.allocations enable row level security;
alter table public.volunteer_assignments enable row level security;
alter table public.activity_log enable row level security;
alter table public.notifications enable row level security;

create policy "profiles self or admin read" on public.profiles for select using (id = (select auth.uid()) or public.current_role() = 'admin');
create policy "profiles self update" on public.profiles for update using (id = (select auth.uid())) with check (id = (select auth.uid()));
create policy "organizations visible to signed in" on public.organizations for select to authenticated using (true);
create policy "owners create organization" on public.organizations for insert to authenticated with check (owner_id = (select auth.uid()) and kind = public.current_role());
create policy "owners edit organization" on public.organizations for update to authenticated using (owner_id = (select auth.uid()) or public.current_role() = 'admin') with check (owner_id = (select auth.uid()) or public.current_role() = 'admin');
create policy "donations visible to signed in" on public.donations for select to authenticated using (true);
create policy "donors create donations" on public.donations for insert to authenticated with check (public.current_role() = 'donor' and exists (select 1 from public.organizations o where o.id = donor_organization_id and o.owner_id = (select auth.uid()) and o.verification = 'verified'));
create policy "donors update own donation" on public.donations for update to authenticated using (exists (select 1 from public.organizations o where o.id = donor_organization_id and o.owner_id = (select auth.uid()))) with check (exists (select 1 from public.organizations o where o.id = donor_organization_id and o.owner_id = (select auth.uid())));
create policy "allocations visible to signed in" on public.allocations for select to authenticated using (true);
create policy "assignments participant read" on public.volunteer_assignments for select to authenticated using (volunteer_id = (select auth.uid()) or public.current_role() in ('ngo','admin'));
create policy "activity admin read" on public.activity_log for select to authenticated using (public.current_role() = 'admin');
create policy "notifications own read" on public.notifications for select to authenticated using (user_id = (select auth.uid()));

-- Atomic claim: row lock, expiry/safety checks and capacity enforcement share one transaction.
create function public.claim_donation(p_donation_id uuid, p_ngo_id uuid, p_meal_count integer) returns uuid
language plpgsql security definer set search_path = '' as $$
declare d public.donations%rowtype; allocated integer; result_id uuid;
begin
  if (select auth.uid()) is null or public.current_role() <> 'ngo' then raise exception 'NGO role required'; end if;
  if p_meal_count <= 0 then raise exception 'Meal count must be positive'; end if;
  if not exists (select 1 from public.organizations o where o.id=p_ngo_id and o.owner_id=(select auth.uid()) and o.kind='ngo' and o.verification='verified') then raise exception 'Verified NGO organization required'; end if;
  select * into d from public.donations where id=p_donation_id for update;
  if not found or d.status not in ('published','partially_allocated') or d.available_until <= now() or not d.safety_declared then raise exception 'Donation unavailable, expired or unsafe'; end if;
  select coalesce(sum(meal_count),0) into allocated from public.allocations where donation_id=p_donation_id and status <> 'cancelled';
  if allocated + p_meal_count > d.meal_count then raise exception 'Allocation exceeds remaining meals'; end if;
  insert into public.allocations(donation_id,ngo_organization_id,meal_count) values(p_donation_id,p_ngo_id,p_meal_count) returning id into result_id;
  update public.donations set status=case when allocated+p_meal_count=d.meal_count then 'allocated'::public.donation_status else 'partially_allocated'::public.donation_status end where id=p_donation_id;
  insert into public.activity_log(actor_id,entity_type,entity_id,action,details) values((select auth.uid()),'donation',p_donation_id,'allocated',jsonb_build_object('allocation_id',result_id,'meal_count',p_meal_count));
  return result_id;
end $$;
revoke all on function public.claim_donation(uuid,uuid,integer) from public;
grant execute on function public.claim_donation(uuid,uuid,integer) to authenticated;
