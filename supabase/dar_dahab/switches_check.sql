-- Reads only, changes nothing. What each switch says in the hub and what Dar
-- Dahab's app really shows today.
select f.title_ar as "الأداة",
       case coalesce(o.state, 'auto') when 'on' then 'مفتوح' when 'off' then 'مغلق' else 'حسب الخطة' end as "المفتاح في القاعدة",
       case when private.feature_open(s.id, f.key) then 'مفتوحة' else 'مغلقة' end as "في التطبيق اليوم",
       case when (o.state = 'on') and not f.released then 'المفتاح لا يعمل اليوم' else '' end as "ملاحظة"
from public.shops s cross join public.features f
left join public.shop_features o on o.shop_id = s.id and o.feature = f.key
order by f.sort;
