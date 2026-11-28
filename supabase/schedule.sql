
-- جدولة المزامنة اليومية للورد

select cron.schedule(
  'sync-wird-daily',
  '30 21 * * *',
  $$
  select net.http_post(
    url := 'https://ijspiqrrqccdsvrlkmol.supabase.co/functions/v1/sync-wird?date=' ||
           to_char(
             (now() at time zone 'Africa/Cairo') + interval '1 day',
             'YYYY-MM-DD'
           ),
    headers := jsonb_build_object(
      'Authorization',
      'Bearer YOUR_SERVICE_ROLE_KEY'
    )
  );
  $$
);
