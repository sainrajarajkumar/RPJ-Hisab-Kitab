# RPJ Hisab Kitab

Private three-member hisab and pair-chat application for Raja, Piyaro and Jalal.

## Stack
- Vite + JavaScript frontend
- Supabase Auth, PostgreSQL, Row Level Security and Realtime
- Installable mobile-first PWA shell
- No Firebase

## Local setup
1. Install Node.js 20+.
2. Open the Supabase project.
3. Run migrations in order from `supabase/migrations/` in the Supabase SQL Editor.
4. Keep public sign-up disabled. Create Raja's Auth user first, then insert Raja's UUID into `public.profiles` as `admin` (see the comment at the end of migration 001).
5. Deploy `supabase/functions/admin-create-member/index.ts` using the Supabase CLI and set `SUPABASE_SERVICE_ROLE_KEY` as an Edge Function secret. Raja can then create Piyaro and Jalal from the admin screen. Never put this secret in frontend code.
6. The project client URL and publishable key are configured in `src/supabase.js`. For another environment, use `.env` based on `.env.example`.
7. Run `npm install`, then `npm run dev`.

Never put a database password or service-role/secret key in frontend code.

## Current implementation
- Supabase email/password sign-in.
- Pair-wise transaction creation with editable date/time and payment method.
- Creator-only transaction editing with audit history.
- Linked partial/full repayments with outstanding balance calculation.
- Private pair chat with Realtime message updates.
- Member-only transaction history and pair-wise balances.
- PDF statements for one pair or all accounts visible to the signed-in member; daily, weekly, monthly and custom periods.
- In-app notifications with mark-read and manual clear.
- Mobile-first UI, RPJ logo, install manifest and cached app shell.

## Security boundaries
- Transaction reads are limited by RLS to the sender and receiver.
- Chat reads are limited by conversation membership.
- Notifications are limited to their owner.
- Raja's admin role does not grant access to Piyaro–Jalal private financial records or chat.
- Balances are derived from ledger entries and linked repayments, not editable totals.

## Not yet activated or verified
The SQL migrations still need to be run in the Supabase project and the three Auth accounts need to be created and linked. No live production deployment has been made. Daily/weekly report notifications are prepared in code but will not run until the `admin-create-member` and `scheduled-reports` Edge Functions are deployed, the `REPORT_CRON_SECRET` and Supabase Vault secrets are configured, and migration 004 is applied. Push notifications, member deactivation/password-reset tools, backups/restore, and end-to-end security tests are still pending. Do not treat the application as production-ready until those steps and tests are complete.

Developer credit: **Software Made By Raja Raj Kumar · 03337794353**.
