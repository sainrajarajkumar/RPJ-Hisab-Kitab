-- Scheduled report notifications: 10:00 PM Pakistan time = 17:00 UTC.
-- Before running this migration:
-- 1) Deploy supabase/functions/scheduled-reports with the Supabase CLI.
-- 2) Add Edge Function secret REPORT_CRON_SECRET.
-- 3) In Supabase Vault create secrets named rpj_reports_url and rpj_reports_cron_secret.
--    rpj_reports_url = https://ahtmwrzyonyixxptuvca.supabase.co/functions/v1/scheduled-reports
--    rpj_reports_cron_secret must exactly match REPORT_CRON_SECRET.
create extension if not exists pg_cron with schema pg_catalog;
create extension if not exists pg_net with schema extensions;

select cron.unschedule(jobid) from cron.job where jobname='rpj-daily-report';
select cron.unschedule(jobid) from cron.job where jobname='rpj-weekly-report';

select cron.schedule(
  'rpj-daily-report',
  '0 17 * * *',
  $job$
    select net.http_post(
      url := (select decrypted_secret from vault.decrypted_secrets where name='rpj_reports_url' limit 1),
      headers := jsonb_build_object(
        'Content-Type','application/json',
        'x-cron-secret',(select decrypted_secret from vault.decrypted_secrets where name='rpj_reports_cron_secret' limit 1)
      ),
      body := '{}'::jsonb
    );
  $job$
);

select cron.schedule(
  'rpj-weekly-report',
  '0 17 * * 0',
  $job$
    select net.http_post(
      url := (select decrypted_secret from vault.decrypted_secrets where name='rpj_reports_url' limit 1),
      headers := jsonb_build_object(
        'Content-Type','application/json',
        'x-cron-secret',(select decrypted_secret from vault.decrypted_secrets where name='rpj_reports_cron_secret' limit 1)
      ),
      body := '{}'::jsonb
    );
  $job$
);
