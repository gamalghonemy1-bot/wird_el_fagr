import 'dart:convert';
import 'dart:io';
import 'package:adhan/adhan.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:http/http.dart' as http;
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

const doneText = 'الحمد لله الذي بنعمته تتم الصالحات';
const postponedBody = 'حان موعد المراجعة المؤجلة. هل راجعت وردك؟';

final plugin = FlutterLocalNotificationsPlugin();
final actionNotifier = ValueNotifier<String?>(null);
final logNotifier = ValueNotifier<int>(0); // يتغير مع كل تسجيل إنجاز

// ---------- مواقيت الصلاة ----------
const reminderDelay = Duration(minutes: 40); // بعد الأذان
const scheduleDays = 30;
const defaultCity = 'القاهرة';
const cities = <String, List<double>>{
  'القاهرة': [30.0444, 31.2357],
  'الجيزة': [30.0131, 31.2089],
  'الإسكندرية': [31.2001, 29.9187],
  'القليوبية (بنها)': [30.4660, 31.1848],
  'الدقهلية (المنصورة)': [31.0409, 31.3785],
  'الشرقية (الزقازيق)': [30.5877, 31.5020],
  'الغربية (طنطا)': [30.7865, 31.0004],
  'المنوفية (شبين الكوم)': [30.5547, 31.0124],
  'كفر الشيخ': [31.1107, 30.9388],
  'البحيرة (دمنهور)': [31.0364, 30.4694],
  'دمياط': [31.4165, 31.8133],
  'بورسعيد': [31.2653, 32.3019],
  'الإسماعيلية': [30.5965, 32.2715],
  'السويس': [29.9668, 32.5498],
  'الفيوم': [29.3084, 30.8428],
  'بني سويف': [29.0661, 31.0994],
  'المنيا': [28.0871, 30.7618],
  'أسيوط': [27.1809, 31.1837],
  'سوهاج': [26.5591, 31.6957],
  'قنا': [26.1551, 32.7160],
  'الأقصر': [25.6872, 32.6396],
  'أسوان': [24.0889, 32.8998],
  'البحر الأحمر (الغردقة)': [27.2579, 33.8116],
  'مطروح': [31.3543, 27.2373],
  'الوادي الجديد (الخارجة)': [25.4390, 30.5586],
  'شمال سيناء (العريش)': [31.1316, 33.7984],
  'جنوب سيناء (الطور)': [28.2417, 33.6222],
};

// الفجر والظهر والعصر والمغرب فقط؛ العشاء بلا تنبيه.
List<MapEntry<String, DateTime>> prayersOf(DateTime day, String city) {
  final c = cities[city] ?? cities[defaultCity]!;
  final params = CalculationMethod.egyptian.getParameters();
  params.madhab = Madhab.shafi;
  final t = PrayerTimes(Coordinates(c[0], c[1]), DateComponents.from(day), params);
  return [
    MapEntry('الفجر', t.fajr),
    MapEntry('الظهر', t.dhuhr),
    MapEntry('العصر', t.asr),
    MapEntry('المغرب', t.maghrib),
  ];
}

// ---------- الألوان المعتمدة ----------
class C {
  static const bg = Color(0xFF0E2E28);
  static const card = Color(0xFF163E37);
  static const line = Color(0xFF2F5950);
  static const gold = Color(0xFFCCA650);
  static const ink = Color(0xFFF4EAD2);
  static const mute = Color(0xFFADC2B9);
}

const _weekdays = ['الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت', 'الأحد'];
const _months = [
  'يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو',
  'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر',
];

String arDigits(String s) {
  const d = '٠١٢٣٤٥٦٧٨٩';
  return s.replaceAllMapped(RegExp(r'\d'), (m) => d[int.parse(m[0]!)]);
}

String arDate(DateTime d) =>
    arDigits('${_weekdays[d.weekday - 1]} ${d.day} ${_months[d.month - 1]} ${d.year}');

class Bismillah extends StatelessWidget {
  const Bismillah({super.key});
  @override
  Widget build(BuildContext context) => const Text('بسم الله الرحمن الرحيم',
      textAlign: TextAlign.center, style: TextStyle(color: C.gold, fontSize: 19));
}

class Ornament extends StatelessWidget {
  const Ornament({super.key});
  Widget _sq(double angle) => Transform.rotate(
        angle: angle,
        child: Container(
          width: 14,
          height: 14,
          decoration: BoxDecoration(border: Border.all(color: C.gold, width: 1.2)),
        ),
      );
  @override
  Widget build(BuildContext context) {
    final line = Expanded(child: Container(height: 1, color: C.gold.withAlpha(170)));
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(children: [
        line,
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: SizedBox(
            width: 24,
            height: 24,
            child: Stack(alignment: Alignment.center, children: [
              _sq(0),
              _sq(0.7853981634),
              Container(
                  width: 4,
                  height: 4,
                  decoration: const BoxDecoration(color: C.gold, shape: BoxShape.circle)),
            ]),
          ),
        ),
        line,
      ]),
    );
  }
}

String two(int n) => n.toString().padLeft(2, '0');
String dayKey(DateTime d) => '${d.year}-${two(d.month)}-${two(d.day)}';

void onResp(NotificationResponse r) {
  actionNotifier.value = r.actionId ?? 'open';
}

const androidDetails = AndroidNotificationDetails(
  'wird_channel_v2',
  'تذكير الورد اليومي',
  importance: Importance.max,
  priority: Priority.max,
  playSound: true,
  sound: RawResourceAndroidNotificationSound('wird_alert'),
  category: AndroidNotificationCategory.reminder,
  visibility: NotificationVisibility.public,
  actions: [
    AndroidNotificationAction('no', 'لا', showsUserInterface: true),
    AndroidNotificationAction('done', doneText, showsUserInterface: true),
  ],
);

// ---------- الجدولة ----------

String? lastScheduleError;

Future<void> scheduleAll() async {
  try {
    await _scheduleAllImpl();
    lastScheduleError = null;
  } catch (e) {
    lastScheduleError = '$e';
  }
}

// يحاول الجدولة الدقيقة أولاً، وإن رفضها النظام يرجع للجدولة غير الدقيقة.
Future<void> _zs(int id, String title, String body, tz.TZDateTime t) async {
  Future<void> go(AndroidScheduleMode mode) => plugin.zonedSchedule(
        id,
        title,
        body,
        t,
        const NotificationDetails(android: androidDetails),
        androidScheduleMode: mode,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
        payload: 'wird',
      );
  try {
    await go(AndroidScheduleMode.exactAllowWhileIdle);
  } catch (_) {
    await go(AndroidScheduleMode.inexactAllowWhileIdle);
  }
}

Future<void> _scheduleAllImpl() async {
  final p = await SharedPreferences.getInstance();
  await plugin.cancelAll();
  final city = p.getString('city') ?? defaultCity;
  final doneDay = p.getString('done');
  final now = tz.TZDateTime.now(tz.local);
  for (var d = 0; d < scheduleDays; d++) {
    final day = DateTime(now.year, now.month, now.day + d);
    if (dayKey(day) == doneDay) continue;
    final prayers = prayersOf(day, city);
    for (var k = 0; k < prayers.length; k++) {
      final t = tz.TZDateTime.fromMillisecondsSinceEpoch(
          tz.local, prayers[k].value.add(reminderDelay).millisecondsSinceEpoch);
      if (!t.isAfter(now)) continue;
      await _zs(d * 10 + k, 'وردك اليومي',
          'هل راجعت وردك اليومي؟ (بعد صلاة ${prayers[k].key})', t);
    }
  }

  // تأجيل «لاحقًا» يجب أن يبقى حتى لو أُعيدت الجدولة (cancelAll يمسحه)
  final pp = p.getInt('pp');
  if (pp != null && pp > now.millisecondsSinceEpoch && dayKey(now) != doneDay) {
    await _zs(900, 'وردك اليومي', postponedBody,
        tz.TZDateTime.fromMillisecondsSinceEpoch(tz.local, pp));
  }

  // تنبيه أخير إن لم يُفتح التطبيق طوال المدة
  await _zs(800, 'وردك اليومي', 'افتح التطبيق لتستمر تذكيرات الورد.',
      tz.TZDateTime(tz.local, now.year, now.month, now.day + scheduleDays, 12));
}

Future<void> postponeTwoHours() async {
  final t = tz.TZDateTime.now(tz.local).add(const Duration(hours: 2));
  final p = await SharedPreferences.getInstance();
  await p.setInt('pp', t.millisecondsSinceEpoch);
  await _zs(900, 'وردك اليومي', postponedBody, t);
}

// يسجّل إنجاز اليوم (للسجل ولإيقاف تذكيرات اليوم)
Future<void> recordDone() async {
  final p = await SharedPreferences.getInstance();
  final k = dayKey(DateTime.now());
  await p.setString('done', k);
  await p.remove('pp');
  final days = p.getStringList('doneDays') ?? <String>[];
  if (!days.contains(k)) {
    days.add(k);
    await p.setStringList('doneDays', days);
  }
  logNotifier.value++;
  await scheduleAll();
}

void _setLocalZone() {
  final off = DateTime.now().timeZoneOffset;
  tz.Location? pick;
  try {
    final cairo = tz.getLocation('Africa/Cairo');
    if (tz.TZDateTime.now(cairo).timeZoneOffset == off) pick = cairo;
  } catch (_) {}
  pick ??= tz.timeZoneDatabase.locations.values.firstWhere(
    (l) => tz.TZDateTime.now(l).timeZoneOffset == off,
    orElse: () => tz.UTC,
  );
  tz.setLocalLocation(pick);
}

// ---------- ملفات محلية ----------

Future<File> jsonFile(String key) async {
  final dir = await getApplicationDocumentsDirectory();
  return File('${dir.path}/wird_$key.json');
}

Future<File> audioFile(String day, String name) async {
  final dir = await getApplicationDocumentsDirectory();
  return File('${dir.path}/wird_${day}_$name.audio');
}

// هل ملف اليوم يحوي المسارات الثلاثة؟
bool dailyComplete(String body) {
  try {
    final j = jsonDecode(body);
    return j['v'] == 2 && ((j['tracks'] as List?)?.length ?? 0) >= 3;
  } catch (_) {
    return false;
  }
}

const _trackDefs = [
  {'key': 'ayat', 'title': 'الآيات'},
  {'key': 'tafsir', 'title': 'التفسير'},
  {'key': 'hadith', 'title': 'الحديث الشريف'},
];

// ---------- عنوان الاستضافة (قابل للتغيير دون تحديث التطبيق) ----------
// CONFIG_URL: رابط ملف JSON صغير فيه {"audio_base_url": "..."}؛ يُقرأ عند تشغيل التطبيق ويُحفظ على الجهاز.
// AUDIO_BASE_URL: قيمة احتياطية تُحدَّد وقت البناء.
const _envConfigUrl = String.fromEnvironment('CONFIG_URL');
const _envBaseUrl = String.fromEnvironment('AUDIO_BASE_URL');
String? _audioBase;

String _trimSlash(String s) => s.trim().replaceAll(RegExp(r'/+$'), '');

Future<String> audioBaseUrl() async {
  final cached = _audioBase;
  if (cached != null) return cached;
  final p = await SharedPreferences.getInstance();
  String? base;
  if (_envConfigUrl.isNotEmpty) {
    try {
      final r = await http.get(Uri.parse(_envConfigUrl)).timeout(const Duration(seconds: 8));
      if (r.statusCode == 200) {
        final v = jsonDecode(utf8.decode(r.bodyBytes))['audio_base_url'];
        if (v is String && v.trim().isNotEmpty) {
          base = _trimSlash(v);
          await p.setString('cfg_base', base);
        }
      }
    } catch (_) {}
  }
  base ??= p.getString('cfg_base');
  if (base == null && _envBaseUrl.isNotEmpty) base = _trimSlash(_envBaseUrl);
  base ??= 'https://github.com/gamalghonemy1-bot/wird_el_youm/releases/download';
  return _audioBase = base;
}

// هل الرابط موجود؟ نطلب أول بايت فقط ونغلق الاتصال دون قراءة الملف.
Future<bool> _exists(String url) async {
  final c = http.Client();
  try {
    final req = http.Request('GET', Uri.parse(url))..headers['Range'] = 'bytes=0-0';
    final res = await c.send(req).timeout(const Duration(seconds: 15));
    return res.statusCode == 200 || res.statusCode == 206;
  } finally {
    c.close();
  }
}

// يبني JSON ورد اليوم: BASE/<التاريخ>/ayat.ogg و tafsir.ogg و hadith.ogg
// يرجع null إن لم توجد ملفات، ويرمي خطأ عند انقطاع الاتصال أو نقص الإعدادات.
Future<String?> fetchDaily(String key) async {
  final base = await audioBaseUrl();
  final found = await Future.wait(_trackDefs.map((t) async {
    final k = t['key']!;
    final url = '$base/$key/$k.ogg';
    if (!await _exists(url)) return null;
    return <String, String>{'key': k, 'title': t['title']!, 'url': url};
  }));
  final tracks = found.whereType<Map<String, String>>().toList();
  if (tracks.isEmpty) return null;
  return jsonEncode({'v': 2, 'date': key, 'tracks': tracks});
}

// ---------- تحميل اليوم (الملفات الثلاثة معًا، مرة واحدة) ----------
final Map<String, Future<void>> _dayDownloads = {};

// استدعاءات متزامنة لنفس اليوم تشترك في تحميل واحد.
Future<void> ensureDay(String day, List tracks) {
  // ملاحظة: دالة whenComplete يجب ألا ترجع قيمة (remove يرجع نفس الـ Future فيعلّق الانتظار)
  return _dayDownloads[day] ??= _downloadDay(day, tracks).whenComplete(() {
    _dayDownloads.remove(day);
  });
}

Future<void> _downloadDay(String day, List tracks) async {
  for (final t in tracks) {
    if (t is! Map) continue;
    final af = await audioFile(day, t['key']);
    if (await af.exists() && await af.length() > 0) continue;
    final r = await http.get(Uri.parse(t['url'])).timeout(const Duration(seconds: 120));
    if (r.statusCode == 200 && r.bodyBytes.isNotEmpty) {
      final tmp = File('${af.path}.part');
      await tmp.writeAsBytes(r.bodyBytes, flush: true);
      await tmp.rename(af.path);
    }
  }
}

// يمسح من الجهاز ملفات الأيام الأقدم من keepDays (تُحمَّل مجددًا إن فُتحت).
Future<void> cleanupOldDays({int keepDays = 60}) async {
  try {
    final dir = await getApplicationDocumentsDirectory();
    final cutoff = dayKey(DateTime.now().subtract(Duration(days: keepDays)));
    final re = RegExp(r'^wird_(\d{4}-\d{2}-\d{2})(_[a-z]+\.audio(\.part)?|\.json)$');
    await for (final e in dir.list()) {
      if (e is! File) continue;
      final m = re.firstMatch(e.uri.pathSegments.last);
      if (m != null && m.group(1)!.compareTo(cutoff) < 0) {
        try {
          await e.delete();
        } catch (_) {}
      }
    }
  } catch (_) {}
}

// يحمّل المسار من الملف المحلي؛ وإن كان تالفًا يحذفه ويشغّل من الرابط
// (فيُعاد تحميله سليمًا في المزامنة التالية بدل أن يبقى التالف للأبد).
Future<void> loadTrack(AudioPlayer player, String day, Map t) async {
  final af = await audioFile(day, t['key']);
  if (await af.exists()) {
    try {
      await player.setFilePath(af.path);
      return;
    } catch (_) {
      try {
        await af.delete();
      } catch (_) {}
    }
  }
  await player.setUrl(t['url']);
}

// ---------- بدء التطبيق ----------

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  ErrorWidget.builder = (d) => Material(
      child: Center(
          child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text('حدث خطأ: ${d.exception}', textDirection: TextDirection.rtl))));
  await initNotificationsCore();
  runApp(const WirdApp());
  setupNotifications();
}

// تهيئة سريعة قبل رسم الشاشة، لنعرف هل فُتح التطبيق من إشعار.
Future<void> initNotificationsCore() async {
  try {
    final p = await SharedPreferences.getInstance();
    if (p.getString('first') == null) {
      await p.setString('first', dayKey(DateTime.now()));
    }
  } catch (_) {}
  try {
    tzdata.initializeTimeZones();
    _setLocalZone();
  } catch (_) {}
  try {
    await plugin.initialize(
      const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher')),
      onDidReceiveNotificationResponse: onResp,
    );
    final launch = await plugin.getNotificationAppLaunchDetails();
    if (launch?.didNotificationLaunchApp == true) {
      actionNotifier.value = launch!.notificationResponse?.actionId ?? 'open';
    }
  } catch (_) {}
}

Future<void> setupNotifications() async {
  final a = plugin.resolvePlatformSpecificImplementation<
      AndroidFlutterLocalNotificationsPlugin>();
  try {
    await a?.requestNotificationsPermission();
  } catch (_) {}
  await scheduleAll();
}

class WirdApp extends StatelessWidget {
  const WirdApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'الورد اليومي',
        debugShowCheckedModeBanner: false,
        locale: const Locale('ar'),
        builder: (c, w) => Directionality(textDirection: TextDirection.rtl, child: w!),
        theme: ThemeData(
          useMaterial3: true,
          brightness: Brightness.dark,
          fontFamily: 'serif',
          scaffoldBackgroundColor: C.bg,
          colorScheme: const ColorScheme.dark(
            primary: C.gold,
            onPrimary: C.bg,
            secondary: C.gold,
            surface: C.card,
            onSurface: C.ink,
            outline: C.line,
          ),
          appBarTheme: const AppBarTheme(
            backgroundColor: C.bg,
            foregroundColor: C.ink,
            elevation: 0,
            centerTitle: true,
          ),
          snackBarTheme: const SnackBarThemeData(
            backgroundColor: C.card,
            contentTextStyle: TextStyle(color: C.ink),
          ),
          dividerColor: C.line,
        ),
        home: const Root(),
      );
}

// يعرض رسالة التذكير بملء الشاشة إذا جاء المستخدم من إشعار، وإلا الصفحة الرئيسية.
class Root extends StatefulWidget {
  const Root({super.key});
  @override
  State<Root> createState() => _RootState();
}

class _RootState extends State<Root> {
  String? reminder;

  String? _take() {
    final a = actionNotifier.value;
    actionNotifier.value = null;
    return a;
  }

  void _check() {
    final a = _take();
    if (a != null && mounted) setState(() => reminder = a);
  }

  @override
  void initState() {
    super.initState();
    reminder = _take();
    actionNotifier.addListener(_check);
  }

  @override
  void dispose() {
    actionNotifier.removeListener(_check);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => reminder == null
      ? const HomePage()
      : ReminderScreen(
          key: ValueKey(reminder),
          action: reminder!,
          onOpenApp: () => setState(() => reminder = null),
        );
}

// ---------- شاشة التذكير ----------

class ReminderScreen extends StatefulWidget {
  final String action; // open | no | done
  final VoidCallback onOpenApp;
  const ReminderScreen({super.key, required this.action, required this.onOpenApp});
  @override
  State<ReminderScreen> createState() => _ReminderScreenState();
}

class _ReminderScreenState extends State<ReminderScreen> {
  late String stage; // ask | review
  String mode = 'both';
  final player = AudioPlayer();

  @override
  void initState() {
    super.initState();
    stage = widget.action == 'no' ? 'review' : 'ask';
    if (widget.action == 'done') {
      WidgetsBinding.instance.addPostFrameCallback((_) => _done());
    } else {
      _init();
    }
  }

  @override
  void dispose() {
    player.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    final p = await SharedPreferences.getInstance();
    mode = p.getString('mode') ?? 'both';
    if (p.getString('done') == dayKey(DateTime.now())) {
      widget.onOpenApp();
      return;
    }
    if (mounted) setState(() {});
    if (stage == 'ask' && (mode == 'sound' || mode == 'both')) _play();
  }

  Future<void> _play() async {
    try {
      final key = dayKey(DateTime.now());
      final f = await jsonFile(key);
      if (!await f.exists()) return;
      final tracks = (jsonDecode(await f.readAsString())['tracks'] as List?) ?? [];
      if (tracks.isEmpty) return;
      final t = tracks.first as Map;
      await loadTrack(player, key, t);
      await player.play();
    } catch (_) {}
  }

  Future<void> _closeApp() async {
    try {
      await player.stop();
    } catch (_) {}
    await SystemNavigator.pop();
  }

  Future<void> _done() async {
    await recordDone();
    await _closeApp();
  }

  Future<void> _no() async {
    await player.stop();
    if (mounted) setState(() => stage = 'review');
  }

  Future<void> _reviewNow() async {
    await player.stop();
    widget.onOpenApp();
  }

  Future<void> _later() async {
    await postponeTwoHours();
    await _closeApp();
  }

  Widget _btn(String text, VoidCallback onTap, {bool filled = true}) {
    const pad = EdgeInsets.symmetric(vertical: 18);
    return SizedBox(
      width: double.infinity,
      child: filled
          ? FilledButton(
              onPressed: onTap,
              style: FilledButton.styleFrom(
                  backgroundColor: C.gold,
                  foregroundColor: C.bg,
                  shape: const StadiumBorder(),
                  padding: pad),
              child: Text(text,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)))
          : OutlinedButton(
              onPressed: onTap,
              style: OutlinedButton.styleFrom(
                  foregroundColor: C.gold,
                  side: const BorderSide(color: C.gold),
                  shape: const StadiumBorder(),
                  padding: pad),
              child: Text(text,
                  textAlign: TextAlign.center, style: const TextStyle(fontSize: 19))),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ask = stage == 'ask';
    final showText = ask ? mode != 'sound' : true;
    return Scaffold(
      backgroundColor: C.bg,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Bismillah(),
              const Ornament(),
              const SizedBox(height: 28),
              Container(
                width: 120,
                height: 120,
                decoration: BoxDecoration(
                  color: C.card,
                  shape: BoxShape.circle,
                  border: Border.all(color: C.gold, width: 1.5),
                ),
                child: Icon(ask && mode == 'sound' ? Icons.volume_up : Icons.menu_book,
                    size: 56, color: C.gold),
              ),
              const SizedBox(height: 28),
              if (showText)
                Text(
                  ask ? 'هل راجعت وردك اليومي؟' : 'هل تود المراجعة الآن؟',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      fontSize: 32, fontWeight: FontWeight.bold, color: C.ink),
                )
              else
                const Text('وردك اليومي',
                    style: TextStyle(fontSize: 30, fontWeight: FontWeight.bold, color: C.ink)),
              const SizedBox(height: 48),
              if (ask) ...[
                _btn(doneText, _done),
                const SizedBox(height: 16),
                _btn('لا', _no, filled: false),
              ] else ...[
                _btn('نعم', _reviewNow),
                const SizedBox(height: 16),
                _btn('لاحقًا (بعد ساعتين)', _later, filled: false),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

// ---------- الصفحة الرئيسية ----------

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  Map<String, dynamic>? data;
  String status = 'جاري التحميل...';
  @override
  void initState() {
    super.initState();
    cleanupOldDays();
    _load();
  }

  Future<void> _load() async {
    final key = dayKey(DateTime.now());
    final f = await jsonFile(key);
    if (await f.exists()) {
      data = jsonDecode(await f.readAsString());
      status = '';
      if (mounted) setState(() {});
    }
    await _sync(key, f);
  }

  Future<void> _sync(String key, File f) async {
    try {
      final body = await fetchDaily(key);
      if (body != null) {
        await f.writeAsString(body);
        data = jsonDecode(body);
        status = '';
        if (mounted) setState(() {});
        await ensureDay(key, (data!['tracks'] as List?) ?? []);
      } else if (data == null) {
        status = 'لم يُرفع ورد اليوم بعد.';
      }
    } catch (e) {
      if (data == null) status = 'تعذر الاتصال بالخادم.\n\n$e';
    }
    if (mounted) setState(() {});
  }

  Future<void> _markDone() async {
    await recordDone();
    if (!mounted) return;
    setState(() => done = true);
    await _loadLog();
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('تقبّل الله منك. تم تسجيل الإنجاز.')));
  }

  Widget _logCard() {
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 4),
      decoration: BoxDecoration(
        color: C.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: C.line),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('سجل الإنجاز', style: TextStyle(fontSize: 22, color: C.gold)),
        const SizedBox(height: 10),
        for (final e in log)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 13),
            decoration: const BoxDecoration(border: Border(top: BorderSide(color: C.line))),
            child: Row(children: [
              Text(e.key, style: const TextStyle(fontSize: 19, color: C.ink)),
              const Spacer(),
              Text(e.value ? 'تم √' : 'لم يتم',
                  style: TextStyle(fontSize: 18, color: e.value ? C.gold : C.mute)),
            ]),
          ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tracks = (data?['tracks'] as List?) ?? [];
    return Scaffold(
      body: SafeArea(
        child: Stack(children: [
          ListView(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
            children: [
              const Bismillah(),
              const Ornament(),
              const SizedBox(height: 6),
              const Text('ورد اليوم',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 46, fontWeight: FontWeight.bold, color: C.ink)),
              const SizedBox(height: 4),
              Text(arDate(DateTime.now()),
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 15, color: C.mute)),
              const SizedBox(height: 22),
              if (data == null)
                Padding(
                    padding: const EdgeInsets.all(20),
                    child: Text(status,
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 16, color: C.mute))),
              if (tracks.isNotEmpty) TrackList(day: dayKey(DateTime.now()), tracks: tracks),
              const SizedBox(height: 8),
              FilledButton.icon(
                onPressed: () => Navigator.push(
                    context, MaterialPageRoute(builder: (_) => const MonthlyReviewPage())),
                icon: const Icon(Icons.calendar_month),
                label: const Text('مراجعة الإنجاز الشهري',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                style: FilledButton.styleFrom(
                  backgroundColor: C.gold,
                  foregroundColor: C.bg,
                  shape: const StadiumBorder(),
                  padding: const EdgeInsets.all(17),
                ),
              ),
              const SizedBox(height: 14),
              OutlinedButton.icon(
                onPressed: () => Navigator.push(
                    context, MaterialPageRoute(builder: (_) => const ArchivePage())),
                icon: const Icon(Icons.history, size: 20),
                label: const Text('ورد يوم سابق', style: TextStyle(fontSize: 18)),
                style: OutlinedButton.styleFrom(
                  foregroundColor: C.gold,
                  side: const BorderSide(color: C.gold),
                  shape: const StadiumBorder(),
                  padding: const EdgeInsets.all(14),
                ),
              ),
            ],
          ),
          Positioned(
            top: 0,
            left: 4,
            child: IconButton(
              icon: const Icon(Icons.settings_outlined, color: C.mute),
              onPressed: () => Navigator.push(
                  context, MaterialPageRoute(builder: (_) => const SettingsPage())),
            ),
          ),
        ]),
      ),
    );
  }
}

// ---------- مشغّل مسارات يوم (للرئيسية وللأرشيف) ----------

AudioPlayer? _activePlayer; // مشغّل واحد فقط يعمل في كل مرة

class TrackList extends StatefulWidget {
  final String day;
  final List tracks;
  const TrackList({super.key, required this.day, required this.tracks});
  @override
  State<TrackList> createState() => _TrackListState();
}

class _TrackListState extends State<TrackList> {
  final player = AudioPlayer();
  String? current;
  String? preparingKey;
  bool _downloaded = false;

  @override
  void dispose() {
    if (identical(_activePlayer, player)) _activePlayer = null;
    player.dispose();
    super.dispose();
  }

  Future<void> _toggle(Map t) async {
    final name = t['key'] as String;
    if (current == name) {
      player.playing ? await player.pause() : await player.play();
      return;
    }
    try {
      if (!_downloaded) {
        // أول تشغيل ليوم: نحمّل الملفات الثلاثة معًا ثم نشغّل من الجهاز
        setState(() => preparingKey = name);
        try {
          await ensureDay(widget.day, widget.tracks);
          _downloaded = true;
        } catch (_) {}
        if (!mounted) return;
        setState(() => preparingKey = null);
      }
      await loadTrack(player, widget.day, t);
      current = name;
      final other = _activePlayer;
      if (other != null && !identical(other, player)) await other.pause();
      _activePlayer = player;
      await player.play();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('تعذر تشغيل الملف الصوتي.')));
      }
    }
  }

  Widget _card(Map t) {
    return StreamBuilder<PlayerState>(
      stream: player.playerStateStream,
      builder: (c, s) {
        final isCur = current == t['key'];
        final playing = isCur &&
            (s.data?.playing ?? false) &&
            s.data?.processingState != ProcessingState.completed;
        return Container(
          margin: const EdgeInsets.only(bottom: 14),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: C.card,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: C.line),
          ),
          child: Column(children: [
            Row(children: [
              Expanded(
                child: Text('${t['title']}',
                    style: const TextStyle(fontSize: 24, color: C.ink)),
              ),
              InkWell(
                customBorder: const CircleBorder(),
                onTap: preparingKey != null ? null : () => _toggle(t),
                child: Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: playing ? C.gold : Colors.transparent,
                    border: Border.all(color: C.gold, width: 1.5),
                  ),
                  child: preparingKey == t['key']
                      ? const Padding(
                          padding: EdgeInsets.all(11),
                          child: CircularProgressIndicator(strokeWidth: 2, color: C.gold))
                      : Icon(playing ? Icons.pause : Icons.play_arrow,
                          size: 24, color: playing ? C.bg : C.gold),
                ),
              ),
            ]),
            if (isCur)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: StreamBuilder<Duration>(
                  stream: player.positionStream,
                  builder: (c, ps) {
                    final dur = player.duration?.inMilliseconds ?? 0;
                    final pos = ps.data?.inMilliseconds ?? 0;
                    return LinearProgressIndicator(
                      value: dur > 0 ? (pos / dur).clamp(0.0, 1.0) : 0,
                      color: C.gold,
                      backgroundColor: C.line,
                      minHeight: 3,
                    );
                  },
                ),
              ),
          ]),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) =>
      Column(children: [for (final t in widget.tracks) _card(t as Map)]);
}

// ---------- ورد يوم سابق ----------

const arabicMonths = [
  'يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو',
  'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر',
];
const firstArchiveYear = 2025;

class ArchivePage extends StatefulWidget {
  const ArchivePage({super.key});
  @override
  State<ArchivePage> createState() => _ArchivePageState();
}

class _ArchivePageState extends State<ArchivePage> {
  late int y, m, d;
  List tracks = [];
  String status = '';
  bool loading = true;
  int _req = 0; // لتجاهل رد قديم إذا غيّر المستخدم التاريخ بسرعة

  @override
  void initState() {
    super.initState();
    final n = DateTime.now(); // الافتراضي: اليوم الحالي
    y = n.year;
    m = n.month;
    d = n.day;
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  String get key => '$y-${two(m)}-${two(d)}';
  int get _maxDay => DateTime(y, m + 1, 0).day;

  Future<void> _load() async {
    final req = ++_req;
    final k = key;
    setState(() {
      loading = true;
      status = '';
      tracks = [];
    });
    String? body;
    var netFail = false;
    try {
      final f = await jsonFile(k);
      String? cached;
      if (await f.exists()) cached = await f.readAsString();
      if (cached != null && dailyComplete(cached)) {
        body = cached;
      } else {
        try {
          body = await fetchDaily(k);
        } catch (_) {
          netFail = true;
        }
        if (body != null && body != cached) await f.writeAsString(body);
        body ??= cached;
      }
    } catch (_) {}
    if (!mounted || req != _req) return;
    var list = [];
    if (body != null) {
      try {
        list = (jsonDecode(body)['tracks'] as List?) ?? [];
      } catch (_) {}
    }
    setState(() {
      loading = false;
      tracks = list;
      if (list.isEmpty) {
        status = netFail
            ? 'تعذر الاتصال بالخادم. تأكد من الإنترنت.'
            : 'لا يوجد ورد مرفوع لهذا اليوم.';
      }
    });
  }

  Widget _drop(String label, int value, List<DropdownMenuItem<int>> items,
      ValueChanged<int?> onChanged) {
    return InputDecorator(
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<int>(
          isExpanded: true,
          value: value,
          items: items,
          onChanged: onChanged,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final years = <int>{for (var i = firstArchiveYear; i <= DateTime.now().year; i++) i, y}
        .toList()
      ..sort();
    return Scaffold(
      appBar: AppBar(title: const Text('ورد يوم سابق')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(children: [
            Expanded(
              flex: 2,
              child: _drop(
                'اليوم',
                d,
                [for (var i = 1; i <= _maxDay; i++) DropdownMenuItem(value: i, child: Text('$i'))],
                (v) {
                  setState(() => d = v!);
                  _load();
                },
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 3,
              child: _drop(
                'الشهر',
                m,
                [
                  for (var i = 0; i < 12; i++)
                    DropdownMenuItem(value: i + 1, child: Text(arabicMonths[i]))
                ],
                (v) {
                  setState(() {
                    m = v!;
                    if (d > _maxDay) d = _maxDay;
                  });
                  _load();
                },
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 3,
              child: _drop(
                'السنة',
                y,
                [for (final yr in years) DropdownMenuItem(value: yr, child: Text('$yr'))],
                (v) {
                  setState(() {
                    y = v!;
                    if (d > _maxDay) d = _maxDay;
                  });
                  _load();
                },
              ),
            ),
          ]),
          const SizedBox(height: 16),
          if (loading)
            const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()))
          else if (tracks.isEmpty)
            Padding(
                padding: const EdgeInsets.all(20),
                child: Text(status,
                    textAlign: TextAlign.center, style: const TextStyle(fontSize: 16)))
          else
            TrackList(key: ValueKey(key), day: key, tracks: tracks),
        ],
      ),
    );
  }
}

// ---------- الإعدادات ----------

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  String city = defaultCity;
  String mode = 'both';

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      setState(() {
        city = p.getString('city') ?? defaultCity;
        mode = p.getString('mode') ?? 'both';
      });
    });
  }

  Future<void> _setMode(String? v) async {
    if (v == null) return;
    final p = await SharedPreferences.getInstance();
    await p.setString('mode', v);
    setState(() => mode = v);
  }

  Future<void> _testNotifications() async {
    final lines = <String>[];
    try {
      final android = plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      var enabled = await android?.areNotificationsEnabled();
      if (enabled != true) {
        enabled = await android?.requestNotificationsPermission();
      }
      lines.add('إذن الإشعارات: ${enabled == true ? "مفعّل" : "مغلق (فعّله من إعدادات الهاتف)"}');
      final exact = await android?.canScheduleExactNotifications();
      lines.add('المنبهات الدقيقة: ${exact == true ? "مسموحة" : "غير مسموحة (سيتم استخدام الجدولة التقريبية)"}');
      await scheduleAll();
      final pending = await plugin.pendingNotificationRequests();
      lines.add('إشعارات مجدولة: ${pending.length}');
      lines.add('المنطقة الزمنية: ${tz.local.name}');
      if (lastScheduleError != null) lines.add('خطأ الجدولة: $lastScheduleError');
      await plugin.show(999, 'وردك اليومي', 'هذا إشعار تجريبي ✓',
          const NotificationDetails(android: androidDetails), payload: 'wird');
    } catch (e) {
      lines.add('خطأ: $e');
    }
    if (!mounted) return;
    showDialog(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('حالة الإشعارات'),
        content: Text(lines.join('\n')),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('حسنًا'))],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('الإعدادات')),
        body: ListView(children: [
          ListTile(
            title: const Text('المحافظة (لحساب مواقيت الصلاة)'),
            subtitle: DropdownButton<String>(
              isExpanded: true,
              value: cities.containsKey(city) ? city : defaultCity,
              items: [for (final n in cities.keys) DropdownMenuItem(value: n, child: Text(n))],
              onChanged: (v) async {
                if (v == null) return;
                setState(() => city = v);
                final p = await SharedPreferences.getInstance();
                await p.setString('city', v);
                await scheduleAll();
              },
            ),
          ),
          ListTile(
            title: const Text('تنبيهات اليوم (بعد الأذان بـ40 دقيقة)'),
            subtitle: Text([
              for (final e in prayersOf(DateTime.now(), city))
                '${e.key}: الأذان ${TimeOfDay.fromDateTime(e.value).format(context)}'
                    ' ← التنبيه ${TimeOfDay.fromDateTime(e.value.add(reminderDelay)).format(context)}'
            ].join('\n')),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: Text('طريقة التنبيه', style: TextStyle(fontSize: 16)),
          ),
          RadioListTile<String>(
              title: const Text('نص فقط'),
              value: 'text',
              groupValue: mode,
              onChanged: _setMode),
          RadioListTile<String>(
              title: const Text('صوت فقط'),
              value: 'sound',
              groupValue: mode,
              onChanged: _setMode),
          RadioListTile<String>(
              title: const Text('نص وصوت معًا'),
              value: 'both',
              groupValue: mode,
              onChanged: _setMode),
          ListTile(
            title: const Text('اختبار الإشعارات'),
            subtitle: const Text('يرسل إشعارًا فوريًا ويعرض حالة الجدولة'),
            trailing: const Icon(Icons.notifications_active_outlined),
            onTap: _testNotifications,
          ),
        ]),
      );
}

// ---------- مراجعة الإنجاز الشهري ----------

class MonthlyReviewPage extends StatefulWidget {
  const MonthlyReviewPage({super.key});
  @override
  State<MonthlyReviewPage> createState() => _MonthlyReviewPageState();
}

class _MonthlyReviewPageState extends State<MonthlyReviewPage> with WidgetsBindingObserver {
  static const missedColor = Color(0xFFD9826B);
  Set<String> days = {};
  String first = dayKey(DateTime.now());
  bool loaded = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    logNotifier.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    logNotifier.removeListener(_load);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _load();
  }

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    final set = (p.getStringList('doneDays') ?? <String>[]).toSet();
    final f = p.getString('first') ?? dayKey(DateTime.now());
    if (!mounted) return;
    setState(() {
      days = set;
      first = f;
      loaded = true;
    });
  }

  Widget _stat(String label, int n, Color color) => Expanded(
        child: Column(children: [
          Text(arDigits('$n'),
              style: TextStyle(fontSize: 32, fontWeight: FontWeight.bold, color: color)),
          Text(label, style: const TextStyle(fontSize: 15, color: C.mute)),
        ]),
      );

  String _list(List<int> l) => l.isEmpty ? 'لا يوجد' : arDigits(l.join('، '));

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final count = DateTime(now.year, now.month + 1, 0).day;
    final done = <int>[], missed = <int>[], left = <int>[];
    for (var i = 1; i <= count; i++) {
      final k = dayKey(DateTime(now.year, now.month, i));
      if (days.contains(k)) {
        done.add(i);
      } else if (i >= now.day) {
        left.add(i);
      } else if (k.compareTo(first) >= 0) {
        missed.add(i);
      }
    }
    final todayDone = days.contains(dayKey(now));
    // أول الأسبوع السبت
    final offset = (DateTime(now.year, now.month, 1).weekday + 1) % 7;

    Widget cell(int i) {
      final isDone = done.contains(i);
      final isMissed = missed.contains(i);
      return Container(
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: isDone ? C.gold : C.card,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
              color: isMissed ? missedColor : (i == now.day ? C.ink : C.line),
              width: isMissed || i == now.day ? 2 : 1),
        ),
        child: Text(arDigits('$i'),
            style: TextStyle(
                fontSize: 16,
                color: isDone ? C.bg : (isMissed ? missedColor : C.ink))),
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('مراجعة الإنجاز الشهري')),
      body: !loaded
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.all(16), children: [
              Text(arDigits('${_months[now.month - 1]} ${now.year}'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 24, color: C.gold)),
              const SizedBox(height: 12),
              Row(children: [
                _stat('منجز', done.length, C.gold),
                _stat('فائت', missed.length, missedColor),
                _stat('متبقٍ', left.length, C.ink),
              ]),
              const SizedBox(height: 16),
              GridView.count(
                crossAxisCount: 7,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 6,
                crossAxisSpacing: 6,
                children: [
                  for (final w in ['سبت', 'أحد', 'اثن', 'ثلا', 'أربع', 'خمي', 'جمعة'])
                    Center(child: Text(w, style: const TextStyle(fontSize: 13, color: C.mute))),
                  for (var i = 0; i < offset; i++) const SizedBox(),
                  for (var i = 1; i <= count; i++) cell(i),
                ],
              ),
              const SizedBox(height: 16),
              Text('الأيام الفائتة: ${_list(missed)}',
                  style: const TextStyle(fontSize: 17, color: missedColor)),
              const SizedBox(height: 6),
              Text('الأيام المتبقية: ${_list(left)}',
                  style: const TextStyle(fontSize: 17, color: C.ink)),
              const SizedBox(height: 20),
              FilledButton(
                onPressed: todayDone ? null : recordDone,
                style: FilledButton.styleFrom(
                  backgroundColor: C.gold,
                  foregroundColor: C.bg,
                  disabledBackgroundColor: C.card,
                  disabledForegroundColor: C.gold,
                  padding: const EdgeInsets.all(16),
                ),
                child: Text(todayDone ? 'تم تسجيل ورد اليوم ✓' : 'سجّل إنجاز ورد اليوم',
                    style: const TextStyle(fontSize: 19)),
              ),
            ]),
    );
  }
}
