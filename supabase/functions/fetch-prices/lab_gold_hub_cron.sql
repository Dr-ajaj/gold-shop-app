-- TEST ONLY on gold-hub: run fetch-prices every 15 minutes.
-- The anon key is public (it is shipped inside the app); the cron secret is read
-- from Vault inside the database and never appears anywhere else.
create extension if not exists pg_net with schema extensions;
create extension if not exists pg_cron;
select cron.schedule('fetch-prices-15m', '*/15 * * * *', $$
  select net.http_post(
    url := 'https://<project-ref>.supabase.co/functions/v1/fetch-prices',
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'Authorization', 'Bearer <anon key>',
      'x-cron-secret', (select decrypted_secret from vault.decrypted_secrets where name = 'prices_cron_secret')),
    body := '{}'::jsonb,
    timeout_milliseconds := 60000);
$$);
