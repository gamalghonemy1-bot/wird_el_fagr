# الورد اليومي (Flutter / Android)

الصوت اليومي يُستضاف في Releases على مستودع **wird-audio** (انظر README هناك). التطبيق يقرأ الملفات
`<العنوان>/<التاريخ>/ayat.ogg` و `tafsir.ogg` و `hadith.ogg`.

## الإعداد
1. ارفع هذا المجلد كما هو إلى مستودع GitHub.
2. Settings ← Secrets and variables ← Actions، وأضف:
   - `CONFIG_URL` : رابط ملف الإعداد، مثل https://raw.githubusercontent.com/YOUR-USER/wird-audio/main/config.json
   - `AUDIO_BASE_URL` : (احتياطي) مثل https://github.com/YOUR-USER/wird-audio/releases/download
   - `KEYSTORE_BASE64` و `KEYSTORE_PASSWORD` : للتوقيع الثابت (alias = wird)
3. Actions ← Build APK ثم حمّل wird-apk.

## ملاحظات
- تغيير مكان الاستضافة لا يحتاج تحديث التطبيق: عدّل `audio_base_url` في config.json بمستودع الصوت.
- التطبيق يحمّل ملفات اليوم الثلاثة معًا مرة واحدة، ثم يعمل بدون إنترنت. «ورد يوم سابق» يحمّل اليوم المختار كاملًا عند أول تشغيل.
- الأيام الأقدم من 60 يومًا تُمسح من الجهاز تلقائيًا (وتُحمَّل مجددًا إن فُتحت).
- التذكيرات: 7 أيام مجدولة بدقة تتجدد كلما فُتح التطبيق، وبعدها تذكير يومي متكرر تلقائيًا.
- صوت التنبيه: `sound/wird_alert.m4a` (يقبل mp3 / ogg / wav / m4a بنفس الاسم wird_alert).
- تغيير أي Secret لا يحتاج تعديل كود؛ فقط أعد تشغيل Build APK.
