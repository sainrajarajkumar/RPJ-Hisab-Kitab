# RPJ Hisab Kitab

Private three-member hisab and pair-chat application for Raja, Piyaro and Jalal.

## Stack
- Vite + JavaScript frontend
- Supabase Auth, PostgreSQL, Row Level Security and Realtime
- Installable mobile-first PWA
- No Firebase

## Local setup
1. Install Node.js 20+.
2. Create a Supabase project.
3. Run `supabase/migrations/001_initial_schema.sql` in Supabase SQL Editor.
4. Create exactly three Auth users in Supabase Dashboard. Keep public sign-up disabled.
5. Insert each user's Auth UUID into `public.profiles` using the example statements at the bottom of the migration.
6. Copy `.env.example` to `.env`; add the Supabase Project URL and publishable/anon key. Never put the service-role key in frontend code.
7. Run `npm install`, then `npm run dev`.

## Security design
Transactions are visible only to their sender and receiver. Chat messages are visible only to conversation members. Database RPCs validate transaction creation, creator-only editing and linked repayments. Raja's admin role does not grant access to Piyaro–Jalal private records.

## Status
The repository now contains the application shell, responsive UI, Supabase client, original logo, install manifest and initial database migration. It is not yet a deployed production service. Supabase provisioning, account linking, full chat/settlement UI, accurate net balance calculation including settlements, PDF reports, scheduled 10 PM PKT report delivery, push notifications, backup/restore and end-to-end RLS tests remain to be completed and verified.

Developer credit: **Software Made By Raja Raj Kumar · 03337794353**.
