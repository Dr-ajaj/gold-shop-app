-- دار دهب: سجلات الأسعار بتضل آخر قيمة بس.
-- بيمسح سجلات أسعار الذهب والدولار القديمة، وسجل جلب الأسعار، وسجل تشغيل المهام المجدولة.
-- ما بيقرب على المبيعات ولا المشتريات ولا الزبائن ولا المخزون ولا المصاريف ولا الإعدادات.
-- فيه فحص أمان: إذا مو سيرفر دار دهب بيوقف بلا ما يغيّر شي. آمن ينلصق مرتين.
begin;

do $$
begin
  if to_regclass('public.price_snapshots') is null or to_regclass('public.price_fetch_log') is null
     or to_regprocedure('private.trim_price_history()') is not null -- سيرفر قاعدة السعودية / الجود
     or not exists (select 1 from public.shops where customer_no = 1) then
    raise exception 'هاد مو سيرفر دار دهب — ما تغيّر شي';
  end if;
end $$;

-- آخر سعر ذهب وآخر سعر دولار (ومعهم آخر قراءة تلقائية، لأن السيرفر بيقارن فيها).
create or replace function private.keep_latest_prices(p_shop uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  delete from public.price_snapshots p
   where p.shop_id = p_shop and p.id not in (
     (select id from public.price_snapshots where shop_id = p_shop and gold <> '{}'::jsonb
       order by taken_at desc, id limit 1)
     union all
     (select id from public.price_snapshots where shop_id = p_shop and gold <> '{}'::jsonb and source <> 'manual'
       order by taken_at desc, id limit 1)
     union all
     (select id from public.price_snapshots where shop_id = p_shop and source <> 'manual' and gold -> '21' ? 'syp_sell'
       order by taken_at desc, id limit 1)
     union all
     (select id from public.price_snapshots where shop_id = p_shop and usd_sell is not null
       order by taken_at desc, id limit 1)
     union all
     (select id from public.price_snapshots where shop_id = p_shop and usd_sell is not null and source <> 'manual'
       order by taken_at desc, id limit 1)
   );
end $$;

-- سجل الجلب: آخر محاولة، وآخر محاولة حقيقية، وآخر نجاح للذهب وللدولار (لوحة القاعدة بتقرأهن).
create or replace function private.keep_latest_fetch_log(p_shop uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  delete from public.price_fetch_log l
   where l.shop_id = p_shop and l.id not in (
     (select id from public.price_fetch_log where shop_id = p_shop order by at desc, id desc limit 1)
     union all
     (select id from public.price_fetch_log where shop_id = p_shop and gold_status <> 'cached' order by at desc, id desc limit 1)
     union all
     (select id from public.price_fetch_log where shop_id = p_shop and gold_status = 'ok' order by at desc, id desc limit 1)
     union all
     (select id from public.price_fetch_log where shop_id = p_shop and fx_status = 'ok' order by at desc, id desc limit 1)
   );
end $$;

revoke execute on function private.keep_latest_prices(uuid), private.keep_latest_fetch_log(uuid) from public, anon, authenticated;

-- إذا التنضيف تعطّل لأي سبب، السعر الجديد بينحفظ عادي.
create or replace function private.after_price_row()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  begin
    if tg_table_name = 'price_snapshots' then
      perform private.keep_latest_prices(new.shop_id);
    else
      perform private.keep_latest_fetch_log(new.shop_id);
      if to_regclass('cron.job_run_details') is not null then
        delete from cron.job_run_details where end_time < now() - interval '1 day';
      end if;
    end if;
  exception when others then
    raise warning 'price cleanup skipped: %', sqlerrm;
  end;
  return null;
end $$;
revoke execute on function private.after_price_row() from public, anon, authenticated;

drop trigger if exists zz_keep_latest on public.price_snapshots;
create trigger zz_keep_latest after insert on public.price_snapshots
  for each row execute function private.after_price_row();
drop trigger if exists zz_keep_latest on public.price_fetch_log;
create trigger zz_keep_latest after insert on public.price_fetch_log
  for each row execute function private.after_price_row();

-- تنضيف القديم هلأ.
select private.keep_latest_prices(id), private.keep_latest_fetch_log(id) from public.shops;
do $$
begin
  if to_regclass('cron.job_run_details') is not null then
    delete from cron.job_run_details where end_time < now() - interval '1 day';
  end if;
end $$;

commit;

-- النتيجة: أرقام صغيرة (أقل من 6) يعني تمام.
select (select count(*) from public.price_snapshots) as "سجلات الأسعار الباقية",
       (select count(*) from public.price_fetch_log) as "سجل الجلب الباقي";
