-- Owners may edit contact/location fields while pending. Identity and review fields
-- remain immutable to authenticated owners. All review changes go through RPC 002.
drop policy if exists "owners edit organization" on public.organizations;
revoke update on public.organizations from authenticated;
grant update (address, contact_email, contact_phone, latitude, longitude) on public.organizations to authenticated;
create policy "owners update pending contact fields" on public.organizations for update to authenticated
using (owner_id=(select auth.uid()) and verification='pending' and public.current_role() in ('donor','ngo'))
with check (owner_id=(select auth.uid()) and verification='pending' and public.current_role() in ('donor','ngo'));
-- No INSERT/UPDATE/DELETE policy exists for verification_history; it is append-only
-- through the administrator-only review_organization function.
