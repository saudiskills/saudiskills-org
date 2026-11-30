# Saudi Skills — saudiskills.org

موقع المهارات السعودية وبوابة التسجيل والإدارة: الصفحات العامة، والتسجيل، ومتابعة الطلب، وبوابات مدير النظام والمندوب الرسمي والخبراء والمتسابقين.

## البنية

```
[الزائر] --HTTPS--> [Netlify: الصفحات + وظائف الخادم /api/*] <--نشر تلقائي-- [GitHub: main]
                              |
                              v
                 [Supabase: Auth + Postgres (RLS) + Storage]
```

| الجزء | المكان |
|---|---|
| الصفحات | `index.html` (تطبيق صفحة واحدة) و`assets/` |
| ربط البيانات والدخول | `assets/js/sb-shim.js` (يربط الشاشات بـ Supabase) و`assets/js/sb-app.js` (الدخول، تغيير الرقم السري، توجيه الأدوار، صفحة المستخدمين) |
| الإعدادات العامة | `assets/js/config.js` (رابط المشروع والمفتاح العام فقط) |
| وظائف الخادم | `netlify/functions/users.mjs` (إدارة الحسابات) و`password.mjs` (تغيير الرقم السري) |
| قاعدة البيانات | `supabase/schema.sql` والصلاحيات في `docs/roles-permissions.md` |
| النسخ الاحتياطي | `.github/workflows/backup.yml` و`tools/restore.py` |

## إعدادات النشر (Netlify)

- الفرع: `main` · Build command: فارغ · Publish directory: `.` · Functions: `netlify/functions`
- متغيرات البيئة (في Netlify فقط، لا في الكود):
  - `SUPABASE_URL`
  - `SUPABASE_ANON_KEY` (المفتاح العام publishable)
  - `SUPABASE_SERVICE_ROLE_KEY` (المفتاح السري secret / service_role)
  - `INITIAL_PASSWORD` (الرقم السري الأولي للحسابات الجديدة)

## التحديث

1. التعديل على فرع مستقل (مثل `feature/...`) يعطي رابط معاينة من Netlify.
2. بعد الاختبار يُدمج في `main` فيُنشر تلقائياً.
3. التحقق من حالة Published في Netlify ومن الموقع نفسه.

## الرجوع لإصدار سابق

Netlify → Deploys → اختيار نشر سابق ناجح → **Publish deploy**. ثم إصلاح الخطأ في الكود ودمجه.

## النسخ الاحتياطي والاستعادة

- أسبوعياً (الجمعة) تُصدَّر الجداول **مشفّرة** إلى GitHub Actions → backup → Artifacts، وتُحفظ 90 يوماً. يمكن تشغيله يدوياً من Run workflow.
- أسرار المستودع المطلوبة: `SUPABASE_URL` و`SUPABASE_SECRET_KEY` و`BACKUP_PASSPHRASE` (عبارة التشفير، تُحفظ عند مدير النظام).
- فك التشفير: `gpg -d backup.tgz.gpg > backup.tgz && tar xzf backup.tgz`
- الاستعادة: `SUPABASE_URL=... SUPABASE_SECRET_KEY=... python3 tools/restore.py out/docs.json`

## أمان

- لا يوضع المفتاح السري في أي ملف في المستودع أو الصفحات.
- كل صلاحية تُفرض في قاعدة البيانات (Row Level Security)، وإخفاء الشاشات في الواجهة للعرض فقط.
