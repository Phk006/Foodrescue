-- Additive security repair. Roles are copied only from validated signup metadata
-- by a trigger; clients cannot update the protected role column.
alter type public.verification_status add value if not exists 'suspended';
alter table public.organizations add column if not exists contact_email text;
alter table public.organizations add column if not exists contact_phone text;
alter table public.organizations add column if not exists rejection_reason text;

create table if not exists public.verification_history (
 id bigint generated always as identity primary key,
 organization_id uuid not null references public.organizations(id) on delete cascade,
 actor_id uuid not null references public.profiles(id),
 previous_status public.verification_status,
 new_status public.verification_status not null,
 reason text,
 created_at timestamptz not null default now()
);
alter table public.verification_history enable row level security;

create or replace function public.current_role() returns public.user_role
language sql stable security definer set search_path = ''
as $$ select role from public.profiles where id = (select auth.uid()) $$;
revoke all on function public.current_role() from public;
grant execute on function public.current_role() to authenticated;

create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare requested text;
begin
 requested := new.raw_user_meta_data->>'role';
 if requested not in ('donor','ngo','volunteer') then requested := 'volunteer'; end if;
 insert into public.profiles(id,display_name,role)
 values(new.id,coalesce(nullif(trim(new.raw_user_meta_data->>'display_name'),''),'FoodRescue user'),requested::public.user_role)
 on conflict(id) do nothing;
 return new;
end $$;
drop trigger if exists on_auth_user_created_foodrescue on auth.users;
create trigger on_auth_user_created_foodrescue after insert on auth.users
for each row execute function public.handle_new_user();

-- Existing user_metadata is not authoritative. Backfill accounts that predate this trigger;
-- an account cannot gain admin from metadata.
insert into public.profiles(id,display_name,role)
select u.id,coalesce(nullif(trim(u.raw_user_meta_data->>'display_name'),''),'FoodRescue user'),
 case when u.raw_user_meta_data->>'role' in ('donor','ngo','volunteer') then (u.raw_user_meta_data->>'role')::public.user_role else 'volunteer'::public.user_role end
from auth.users u on conflict(id) do nothing;

drop policy if exists "profiles self update" on public.profiles;
drop policy if exists "profiles self or admin read" on public.profiles;
create policy "profiles self or admin read" on public.profiles for select to authenticated
using (id=(select auth.uid()) or public.current_role()='admin');
-- No client role update policy. Profile creation is trigger-owned.
drop policy if exists "organizations visible to signed in" on public.organizations;
create policy "organizations visible to signed in" on public.organizations for select to authenticated
using (owner_id=(select auth.uid()) or public.current_role()='admin' or (verification='verified' and kind='ngo'));
drop policy if exists "owners create organization" on public.organizations;
create policy "owners create organization" on public.organizations for insert to authenticated
with check(owner_id=(select auth.uid()) and kind=public.current_role() and kind in ('donor','ngo') and verification='pending');
drop policy if exists "owners edit organization" on public.organizations;
create policy "owners edit organization" on public.organizations for update to authenticated
using(owner_id=(select auth.uid()) or public.current_role()='admin')
with check((owner_id=(select auth.uid()) and kind=public.current_role() and verification=public.organizations.verification) or public.current_role()='admin');

drop policy if exists "donations visible to signed in" on public.donations;
create policy "donations visible to signed in" on public.donations for select to authenticated
using(public.current_role()='admin' or exists(select 1 from public.organizations o where o.id=donor_organization_id and o.owner_id=(select auth.uid())) or (public.current_role()='ngo' and status in ('published','partially_allocated') and available_until>now() and safety_declared));
drop policy if exists "donors create donations" on public.donations;
create policy "donors create donations" on public.donations for insert to authenticated
with check(public.current_role()='donor' and safety_declared=true and status='published' and is_demo=false and exists(select 1 from public.organizations o where o.id=donor_organization_id and o.owner_id=(select auth.uid()) and o.kind='donor' and o.verification='verified'));
drop policy if exists "donors update own donation" on public.donations;
create policy "donors update own donation" on public.donations for update to authenticated
using(public.current_role()='donor' and status='published' and exists(select 1 from public.organizations o where o.id=donor_organization_id and o.owner_id=(select auth.uid()) and o.verification='verified'))
with check(public.current_role()='donor' and status in ('published','cancelled') and exists(select 1 from public.organizations o where o.id=donor_organization_id and o.owner_id=(select auth.uid()) and o.verification='verified'));

drop policy if exists "allocations visible to signed in" on public.allocations;
create policy "allocations participant read" on public.allocations for select to authenticated
using(public.current_role()='admin' or exists(select 1 from public.organizations o join public.donations d on d.donor_organization_id=o.id where d.id=donation_id and o.owner_id=(select auth.uid())) or exists(select 1 from public.organizations o where o.id=ngo_organization_id and o.owner_id=(select auth.uid())));
drop policy if exists "assignments participant read" on public.volunteer_assignments;
create policy "assignments participant read" on public.volunteer_assignments for select to authenticated
using(volunteer_id=(select auth.uid()) or public.current_role()='admin' or exists(select 1 from public.allocations a join public.organizations o on o.id=a.ngo_organization_id where a.id=allocation_id and o.owner_id=(select auth.uid())));
drop policy if exists "activity admin read" on public.activity_log;
create policy "activity authorized read" on public.activity_log for select to authenticated using(public.current_role()='admin' or actor_id=(select auth.uid()));
create policy "verification history authorized read" on public.verification_history for select to authenticated
using(public.current_role()='admin' or exists(select 1 from public.organizations o where o.id=organization_id and o.owner_id=(select auth.uid())));

create or replace function public.review_organization(p_organization_id uuid,p_status public.verification_status,p_reason text default null) returns void
language plpgsql security definer set search_path = '' as $$
declare old_status public.verification_status; owner uuid;
begin
 if (select auth.uid()) is null or public.current_role()<>'admin' then raise exception 'Administrator authorization required'; end if;
 if p_status not in ('verified','rejected','suspended') then raise exception 'Invalid review status'; end if;
 select verification,owner_id into old_status,owner from public.organizations where id=p_organization_id for update;
 if not found then raise exception 'Organization not found'; end if;
 update public.organizations set verification=p_status,rejection_reason=case when p_status='rejected' then nullif(trim(p_reason),'') else null end where id=p_organization_id;
 insert into public.verification_history(organization_id,actor_id,previous_status,new_status,reason) values(p_organization_id,(select auth.uid()),old_status,p_status,p_reason);
 insert into public.activity_log(actor_id,entity_type,entity_id,action,details) values((select auth.uid()),'organization',p_organization_id,'verification_'||p_status,jsonb_build_object('reason',p_reason));
 insert into public.notifications(user_id,kind,payload) values(owner,'organization_verification',jsonb_build_object('status',p_status,'reason',p_reason));
end $$;
revoke all on function public.review_organization(uuid,public.verification_status,text) from public;
grant execute on function public.review_organization(uuid,public.verification_status,text) to authenticated;

create or replace function public.claim_donation(p_donation_id uuid,p_ngo_id uuid,p_meal_count integer) returns uuid
language plpgsql security definer set search_path = '' as $$
declare d public.donations%rowtype; allocated integer; result_id uuid;
begin
 if (select auth.uid()) is null or public.current_role()<>'ngo' then raise exception 'NGO role required'; end if;
 if p_meal_count<=0 then raise exception 'Meal count must be positive'; end if;
 if not exists(select 1 from public.organizations o where o.id=p_ngo_id and o.owner_id=(select auth.uid()) and o.kind='ngo' and o.verification='verified') then raise exception 'Verified NGO organization required'; end if;
 select * into d from public.donations where id=p_donation_id for update;
 if not found or d.status not in ('published','partially_allocated') or d.available_until<=now() or not d.safety_declared then raise exception 'Donation unavailable, expired or unsafe'; end if;
 if exists(select 1 from public.allocations where donation_id=p_donation_id and ngo_organization_id=p_ngo_id and status<>'cancelled') then raise exception 'NGO already claimed this donation'; end if;
 select coalesce(sum(meal_count),0) into allocated from public.allocations where donation_id=p_donation_id and status<>'cancelled';
 if allocated+p_meal_count>d.meal_count then raise exception 'Allocation exceeds remaining meals'; end if;
 insert into public.allocations(donation_id,ngo_organization_id,meal_count) values(p_donation_id,p_ngo_id,p_meal_count) returning id into result_id;
 update public.donations set status=case when allocated+p_meal_count=d.meal_count then 'allocated'::public.donation_status else 'partially_allocated'::public.donation_status end where id=p_donation_id;
 insert into public.activity_log(actor_id,entity_type,entity_id,action,details) values((select auth.uid()),'donation',p_donation_id,'allocated',jsonb_build_object('allocation_id',result_id,'meal_count',p_meal_count));
 return result_id;
end $$;
revoke all on function public.claim_donation(uuid,uuid,integer) from public;
grant execute on function public.claim_donation(uuid,uuid,integer) to authenticated;

-- Bootstrap once via SQL Editor as project owner: set the role of a known auth user.
-- update public.profiles set role='admin' where id=(select id from auth.users where email='...');
