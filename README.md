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
4. Create exactly three Auth users (Raja, Piyaro, Jalal). Keep public sign-up disabled.
5. Link each Auth UUID to a matching row in `public.profiles`; the example insert statements are at the end of migration 001.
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
The SQL migrations still need to be run in the Supabase project and the three Auth accounts need to be created and linked. No live production deployment has been made. Automated 10 PM PKT daily/weekly report delivery, push notifications, admin account-management screens, backups/restore, and end-to-end security tests are still pending. Do not treat the application as production-ready until those steps and tests are complete.

Developer credit: **Software Made By Raja Raj Kumar · 03337794353**.
