# السعودية / Saudi shops

```
saudi/
├─ saudi_base/     أساس السعودية: البرنامج الذي نرجع إليه، وليس لزبون
└─ <الزبون>/       مجلد لكل زبون سعودي، باسمه وشعاره وأيقونته وألوانه
```

- دار دهب محل سوري، ومكانها `shops/dar_dahab`. لا شيء منها هنا، ولا شيء من هنا عندها.
- الكود والحسبة مشتركان (`lib/` و`packages/gold_core/`)، ولكل زبون خادمه وبياناته.
- لا يُغيَّر `saudi_base` من أجل زبون: التغيير الخاص به في مجلده.

**زبون جديد** (المجلد يُصنع هنا وحده، لأن البلد `SA`):

```sh
python3 tool/new_shop.py alnoor --name "مجوهرات النور" --name-en "Alnoor" --logo logo.png --no 2
```

After that: its server and its build, as in the [main README](../README.md) and [supabase/README.md](../supabase/README.md).
A customer's own screens go in `lib/shops/saudi/<id>/`. An id is used once over `saudi/` and `shops/`
(`test/shops/shop_folders_test.dart` checks all of this).

`saudi_base` is built by `.github/workflows/trial-apk.yml` («تجربة السعودية», sample data, no server).
Its pictures were made from `saudi_base/source/`.
