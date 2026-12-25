-- ============================================================
-- My Track Evo — запуск почтовых оповещений (один раз вручную).
-- Выполняется в Dashboard -> SQL Editor ПОСЛЕ развёртывания
-- Edge Function notify (см. README, раздел «Оповещения на почту»).
-- ЗАМЕНИТЕ <PROJECT_REF> и <SERVICE_ROLE_KEY> перед выполнением!
-- Заполненный файл НЕ коммитить (service_role-ключ — секрет).
-- ============================================================

create extension if not exists pg_cron;
create extension if not exists pg_net;

-- Снимаем старое расписание, если оно было (идемпотентно).
do $$
begin
  perform cron.unschedule('my-track-evo-notify');
exception when others then
  null; -- задания ещё не было
end;
$$;

-- Каждую минуту функция проверяет дедлайны и распорядок дня
-- и отправляет письма через SMTP (Gmail).
select cron.schedule(
  'my-track-evo-notify',
  '* * * * *',
  $$
  select net.http_post(
    url := 'https://<PROJECT_REF>.supabase.co/functions/v1/notify',
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'Authorization', 'Bearer <SERVICE_ROLE_KEY>'
    ),
    body := '{}'::jsonb
  );
  $$
);

-- Проверка: select * from cron.job;
-- Логи запусков: select * from cron.job_run_details order by start_time desc limit 10;
