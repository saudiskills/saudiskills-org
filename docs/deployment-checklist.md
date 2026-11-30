# قائمة النشر والتحقق

## الإعداد لأول مرة
- [ ] Supabase: تشغيل `schema.sql` في SQL Editor
- [ ] Supabase: إيقاف Allow new users to sign up
- [ ] Supabase: Authentication → URL Configuration: Site URL = https://saudiskills.org، وإضافة رابط Netlify في Redirect URLs
- [ ] Supabase: إنشاء أول مستخدم (Authentication → Users → Add user، Auto Confirm) ثم `bootstrap_admin.sql`
- [ ] GitHub: المستودع ورفع الكود إلى main
- [ ] Netlify: Import from Git → المستودع → main · Build فارغ · Publish `.`
- [ ] Netlify: متغيرات البيئة الأربعة (README)
- [ ] Netlify: ربط النطاق saudiskills.org وتفعيل HTTPS
- [ ] GitHub: أسرار النسخ الاحتياطي SUPABASE_URL وSUPABASE_SECRET_KEY

## التحقق بعد كل نشر
- [ ] حالة Published، والصفحة الرئيسية دون أخطاء 404
- [ ] زائر: التسجيل يعمل، ومتابعة الطلب تعمل، و#portal يعرض شاشة الدخول
- [ ] مستخدم جديد: الدخول بالكلمة المؤقتة ← شاشة تغيير الرقم فقط ← بعد التغيير يدخل لشاشات دوره
- [ ] خبير: يرى مهارته فقط، ولا يفتح صفحة المستخدمين
- [ ] متسابق: حسابه فقط، ولا يدخل البوابة
- [ ] مدير النظام: صفحة المستخدمين، والإنشاء، وإعادة الرقم، والتعطيل
- [ ] رفع ملف وفتحه برابط مؤقت
- [ ] المفتاح السري غير موجود في الكود المنشور
