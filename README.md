# FOODRESCUE

Food redistribution platform foundation for India. See [ARCHITECTURE.md](ARCHITECTURE.md) for the system design and phased implementation plan.

## Setup and security

Requirements: Node.js 20+, npm, and a Supabase project. Copy `.env.example` to `.env.local` and set `NEXT_PUBLIC_SUPABASE_URL` and `NEXT_PUBLIC_SUPABASE_ANON_KEY` from Project Settings → API. Never put a service-role key in client code or a `NEXT_PUBLIC_` variable.

Install and run: `npm install`, then `npm run dev`. Run `npm run typecheck`, `npm run lint`, and `npm run build` for local checks.

Apply migrations in filename order using Supabase CLI: `supabase link --project-ref YOUR_PROJECT_REF` then `supabase db push`. Migrations are `202612210001_initial_schema.sql`, `202612210002_auth_verification.sql`, and `202612210003_organization_owner_security.sql`.

Auth signup creates only donor, NGO, or volunteer profiles. Role authorization reads `public.profiles`, not browser metadata. Donor/NGO organizations start pending; admins review through the protected database function. Routes exist at `/dashboard/donor`, `/dashboard/ngo`, `/dashboard/volunteer`, and `/dashboard/admin`.

### First administrator bootstrap (trusted project owner only)

1. Create a normal account through `/register`; do not choose or request admin (public registration has no admin option).
2. In Supabase Dashboard → Authentication → Users, locate that account and copy its UUID. Confirm the email to complete signup so the profile trigger has run.
3. Open SQL Editor as the trusted Supabase project owner and run this exact statement, replacing the UUID literal with the copied UUID:

```sql
update public.profiles
set role = 'admin'
where id = '00000000-0000-0000-0000-000000000000'::uuid
  and exists (select 1 from auth.users u where u.id = '00000000-0000-0000-0000-000000000000'::uuid);
```

Check the editor reports `UPDATE 1`, then verify with `select id, role from public.profiles where id = 'UUID'::uuid;`. This operation is performed by the database administrator in SQL Editor, never by an app endpoint. No bootstrap function or credentials are created, so there is nothing to disable afterward. Use a unique trusted account and restrict project-owner access.

Current limitations: SQL migrations and RLS have not been run against a configured Supabase database in this workspace. SQL verification scripts and end-to-end authorization/concurrency checks must be run against a real local or hosted Supabase instance before claiming database verification. Dashboards are read-only foundations; claim and delivery workflow is not implemented yet.
