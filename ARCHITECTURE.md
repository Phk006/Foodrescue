# FOODRESCUE architecture and delivery plan

## Phase 1 (implemented): foundation

- Next.js App Router with TypeScript and Tailwind CSS.
- Feature areas: `auth`, `organizations`, `donations`, `matching`, `allocations`, `volunteers`, `verification`, `impact`, and `admin`.
- Shared UI primitives in `components/ui`; domain types and validation in `lib`.
- Supabase browser/server clients are isolated under `lib/supabase`. Server actions own writes and enforce role checks; clients never receive the service role key.
- Migration enables RLS on every public table. Atomic PostgreSQL functions handle claims and state transitions.
- A clearly labeled, local demo mode supports the first product walkthrough without implying real notifications or verification.

## Folder structure

```text
app/                  App Router pages and route handlers
  (auth)/             Sign-in and onboarding
  dashboard/          Role-aware dashboard
components/           Shared and feature UI
  ui/                 Reusable accessible primitives
features/             Domain workflows (donations, matching, delivery)
lib/                  Supabase clients, validation, authorization, utilities
types/                Generated and hand-maintained database types
supabase/
  migrations/         Versioned schema and policies
  seed.sql            Explicitly synthetic demo records
```

## Data model

- `profiles`: auth user, display name, role (`donor`, `ngo`, `volunteer`, `admin`).
- `organizations`: donor/NGO profile, verification state, service area and coordinates.
- `donations`: donor, quantity, food details, safety declaration, pickup window and lifecycle state.
- `allocations`: donation-to-NGO meal allocation; uniqueness prevents duplicate claims.
- `volunteer_assignments`: allocation, volunteer, pickup/delivery checkpoints and proof metadata.
- `activity_log`: append-only record of material actions.
- `notifications`: in-app events, delivered through Supabase Realtime when configured.

All exposed tables have RLS. Claims run in a transaction, lock the donation row, reject expiry/unsafe states and ensure allocated quantity never exceeds offered quantity. State changes use role-checked database functions and are logged atomically.

## Implementation sequence

1. Foundation, typed domain model, schema/RLS and setup guide. (Phase 1)
2. Supabase auth, role-based organization onboarding and server authorization.
3. Donor donation create/list/detail with food safety declarations.
4. NGO matching, atomic allocation and claim workflow.
5. Volunteer assignment, pickup/delivery proof and NGO receipt confirmation.
6. Realtime notifications, OpenStreetMap map and history.
7. Verified impact analytics, admin tools and clearly separated synthetic demo data.
8. End-to-end journey checks and deployment guide.

## Phase 1 boundary

The repository was empty. Phase 1 establishes the architecture and secure database foundation. Supabase credentials are intentionally not fabricated; live auth, storage and realtime need a project URL and anon key. Demo data is separately marked and excluded from real impact totals.
