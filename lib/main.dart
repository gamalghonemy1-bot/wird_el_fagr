import 'dart:convert';
import 'dart:io';
import 'package:adhan/adhan.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:google_fonts/google_fonts.dart';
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
  Widget build(BuildContext context) => Text('بسم الله الرحمن الرحيم',
      textAlign: TextAlign.center, style: GoogleFonts.amiri(color: C.gold, fontSize: 22));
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

// ---------- بيانات الورد (من وصف الإصدار في GitHub) ----------
// سطر واحد في وصف إصدار اليوم، مثل: البقرة 1-20  أو  البقرة 1
const releasesApi = 'https://api.github.com/repos/gamalghonemy1-bot/wird_el_youm/releases';
final infoNotifier = ValueNotifier<Map<String, String>>({}); // التاريخ -> الوصف
DateTime? _infoFetched;

class WirdInfo {
  final String surah;
  final String from;
  final String? to;
  const WirdInfo(this.surah, this.from, this.to);
  String get range => arDigits(to == null ? 'من $from إلى' : 'من $from إلى $to');
  String get full => 'سورة $surah - الآيات $range';
}

final _infoLine = RegExp(
    r'^(?:سورة\s+)?([^0-9]+?)\s*[:\-]?\s+(?:(?:الآيات|من)\s+)*([0-9]+)(?:\s*(?:-|–|—|إلى|الى)\s*([0-9]+)?)?$');

WirdInfo? parseInfo(String? body) {
  if (body == null) return null;
  for (var line in body.split('\n')) {
    for (var i = 0; i < 10; i++) {
      line = line.replaceAll('٠١٢٣٤٥٦٧٨٩'[i], '$i');
    }
    line = line.replaceAll(RegExp('[\u200e\u200f\u202a-\u202e\u2066-\u2069]'), '').trim();
    final m = _infoLine.firstMatch(line);
    if (m != null) return WirdInfo(m.group(1)!.trim(), m.group(2)!, m.group(3));
  }
  return null;
}

Future<void> loadInfo() async {
  try {
    final p = await SharedPreferences.getInstance();
    final all = <String, String>{...infoNotifier.value};
    final saved = p.getString('info');
    if (saved != null) {
      all.addAll(Map<String, String>.from(jsonDecode(saved)));
      infoNotifier.value = {...all};
    }
    // حد GitHub بدون تسجيل دخول 60 طلبًا في الساعة
    final last = _infoFetched;
    if (last != null && DateTime.now().difference(last).inMinutes < 2) return;
    for (var page = 1; page <= 5; page++) {
      final r = await http
          .get(Uri.parse('$releasesApi?per_page=100&page=$page'))
          .timeout(const Duration(seconds: 15));
      if (r.statusCode != 200) return;
      final list = jsonDecode(utf8.decode(r.bodyBytes)) as List;
      for (final e in list) {
        final tag = e['tag_name'];
        if (tag is String) all[tag] = (e['body'] ?? '').toString();
      }
      if (list.length < 100) break;
    }
    _infoFetched = DateTime.now();
    await p.setString('info', jsonEncode(all));
    infoNotifier.value = {...all};
  } catch (_) {}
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
          textTheme: GoogleFonts.cairoTextTheme(ThemeData(brightness: Brightness.dark).textTheme),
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
    loadInfo();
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

  @override
  Widget build(BuildContext context) {
    final tracks = (data?['tracks'] as List?) ?? [];
    return Scaffold(
      body: CustomPaint(
        painter: const StripesPainter(),
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Stack(children: [
                ListView(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                  children: [
                    const Bismillah(),
                    const Ornament(),
                    const SizedBox(height: 6),
                    Text('ورد اليوم',
                        textAlign: TextAlign.center,
                        style: GoogleFonts.cairo(
                            fontSize: 40, height: 1.3, fontWeight: FontWeight.w800, color: C.ink)),
                    Text('﴿رَبَّنَا تَقَبَّلْ مِنَّا إِنَّكَ أَنتَ السَّمِيعُ الْعَلِيمُ﴾',
                        textAlign: TextAlign.center,
                        style: GoogleFonts.amiri(fontSize: 20, color: C.gold)),
                    const SizedBox(height: 18),
                    if (data == null)
                      Padding(
                          padding: const EdgeInsets.all(20),
                          child: Text(status,
                              textAlign: TextAlign.center,
                              style: const TextStyle(fontSize: 16, color: C.mute))),
                    if (tracks.isNotEmpty) TrackList(day: dayKey(DateTime.now()), tracks: tracks),
                    FilledButton.icon(
                      onPressed: () => Navigator.push(context,
                          MaterialPageRoute(builder: (_) => const MonthlyReviewPage())),
                      icon: const Icon(Icons.calendar_today_outlined, size: 20),
                      label: const Text('مراجعة الإنجاز الشهري',
                          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                      style: FilledButton.styleFrom(
                        backgroundColor: C.gold,
                        foregroundColor: C.bg,
                        elevation: 4,
                        shape: const StadiumBorder(),
                        padding: const EdgeInsets.all(14),
                      ),
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      onPressed: () => Navigator.push(
                          context, MaterialPageRoute(builder: (_) => const ArchivePage())),
                      icon: const Icon(Icons.history, size: 20),
                      label: const Text('ورد يوم سابق', style: TextStyle(fontSize: 18)),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: C.gold,
                        side: BorderSide(color: C.gold.withOpacity(0.6)),
                        shape: const StadiumBorder(),
                        padding: const EdgeInsets.all(12),
                      ),
                    ),
                    const SizedBox(height: 30),
                    const Center(
                        child: SizedBox(
                            width: 140,
                            height: 140,
                            child: CustomPaint(painter: KaabaPainter()))),
                    const SizedBox(height: 14),
                    Text('«أحبُّ الأعمالِ إلى اللهِ أدومُها وإنْ قَلَّ»',
                        textAlign: TextAlign.center,
                        style: GoogleFonts.amiri(
                            fontSize: 22, fontWeight: FontWeight.bold, color: C.ink)),
                    const SizedBox(height: 16),
                    const HelpBox(),
                  ],
                ),
                Positioned(
                  top: 14,
                  left: 14,
                  child: IconButton(
                    icon: const Icon(Icons.settings_outlined, color: C.gold),
                    onPressed: () => Navigator.push(
                        context, MaterialPageRoute(builder: (_) => const SettingsPage())),
                  ),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

// خلفية مخططة أفقيًا
class StripesPainter extends CustomPainter {
  const StripesPainter();

  @override
  void paint(Canvas canvas, Size size) {
    const band = 38.0;
    for (var y = 0.0; y < size.height; y += band) {
      final r = Rect.fromLTWH(0, y, size.width, band);
      canvas.drawRect(
          r,
          Paint()
            ..shader = const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFF0A221D), Color(0xFF123A33), Color(0xFF0A221D)],
            ).createShader(r));
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

// رسم الكعبة المشرفة مع القوس والهلال (مساحة رسم 200×200)
class KaabaPainter extends CustomPainter {
  const KaabaPainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 200, size.height / 200);

    Path poly(List<double> v) {
      final p = Path()..moveTo(v[0], v[1]);
      for (var i = 2; i < v.length; i += 2) {
        p.lineTo(v[i], v[i + 1]);
      }
      return p..close();
    }

    void fill(List<double> v, Color c) => canvas.drawPath(poly(v), Paint()..color = c);

    // توهج خلفي
    final glow = Rect.fromCircle(center: const Offset(100, 115), radius: 110);
    canvas.drawOval(
        glow,
        Paint()
          ..shader = RadialGradient(colors: [C.gold.withOpacity(0.18), C.gold.withOpacity(0)])
              .createShader(glow));

    // القوس المتقطع
    final arch = Path()
      ..moveTo(8, 195)
      ..lineTo(8, 92)
      ..quadraticBezierTo(10, 48, 100, 4)
      ..quadraticBezierTo(190, 48, 192, 92)
      ..lineTo(192, 195);
    final dash = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = C.gold.withOpacity(0.55);
    for (final m in arch.computeMetrics()) {
      for (var d = 0.0; d < m.length; d += 9) {
        canvas.drawPath(m.extractPath(d, d + 5), dash);
      }
    }

    // الهلال والنجوم
    final moon = Path()..addOval(Rect.fromCircle(center: const Offset(34, 34), radius: 11));
    final cut = Path()..addOval(Rect.fromCircle(center: const Offset(40, 29), radius: 10));
    canvas.drawPath(
        Path.combine(PathOperation.difference, moon, cut), Paint()..color = C.gold);
    for (final o in const [Offset(148, 14), Offset(166, 36), Offset(17, 62)]) {
      canvas.drawCircle(o, 1.8, Paint()..color = C.gold);
    }

    // المكعب
    fill([100, 36, 166, 65, 100, 93, 34, 65], const Color(0xFF26252B));
    fill([34, 65, 100, 93, 100, 187, 34, 158], const Color(0xFF151419));
    fill([100, 93, 166, 65, 166, 158, 100, 187], const Color(0xFF0C0C10));

    // الحزام الذهبي
    fill([34, 86, 100, 115, 100, 130, 34, 101], C.gold);
    fill([100, 115, 166, 86, 166, 101, 100, 130], const Color(0xFFB8923F));

    // الباب
    fill([118, 132, 142, 121, 142, 166, 118, 177], C.gold);
    fill([123, 135, 137, 129, 137, 162, 123, 168], const Color(0xFF9C7A30));

    // القاعدة
    fill([32, 157, 100, 187, 168, 157, 168, 165, 100, 196, 32, 165], const Color(0xFF8D8F8C));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

// شرح استخدام التطبيق (يظهر ويختفي)
class HelpBox extends StatefulWidget {
  const HelpBox({super.key});
  @override
  State<HelpBox> createState() => _HelpBoxState();
}

class _HelpBoxState extends State<HelpBox> {
  bool open = false;

  @override
  Widget build(BuildContext context) => Column(children: [
        OutlinedButton(
          onPressed: () => setState(() => open = !open),
          style: OutlinedButton.styleFrom(
              foregroundColor: C.gold,
              side: const BorderSide(color: C.line),
              shape: const StadiumBorder()),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.info_outline, size: 18),
            const SizedBox(width: 6),
            Text(open ? 'إخفاء شرح استخدام التطبيق' : 'إظهار شرح استخدام التطبيق'),
            const SizedBox(width: 6),
            Icon(open ? Icons.keyboard_arrow_down : Icons.keyboard_arrow_up, size: 18),
          ]),
        ),
        if (open)
          Container(
            margin: const EdgeInsets.only(top: 12),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: C.card,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: C.line),
            ),
            child: const Text(
              '• اضغط زر التشغيل لسماع الآيات ثم التفسير ثم الحديث.\n'
              '• سجّل إنجاز يومك من «مراجعة الإنجاز الشهري».\n'
              '• «ورد يوم سابق»: اختر اليوم من التقويم.\n'
              '• يصلك التذكير بعد الفجر والظهر والعصر والمغرب بـ40 دقيقة.\n'
              '• اختر محافظتك من الإعدادات (الترس).',
              style: TextStyle(fontSize: 15, height: 1.9, color: C.ink),
            ),
          ),
      ]);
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
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          decoration: BoxDecoration(
            color: C.card,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: C.line),
          ),
          child: Column(children: [
            Row(children: [
              Text('${t['title']}', style: const TextStyle(
                      fontSize: 20, fontWeight: FontWeight.w600, color: C.ink)),
              const SizedBox(width: 10),
              Expanded(
                child: t['key'] == 'hadith'
                    ? const SizedBox()
                    : ValueListenableBuilder<Map<String, String>>(
                        valueListenable: infoNotifier,
                        builder: (_, all, __) {
                          final info = parseInfo(all[widget.day]);
                          return Text(info == null ? '' : '(${info.full})',
                              style: const TextStyle(fontSize: 14, color: C.gold));
                        },
                      ),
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

// شبكة تقويم شهرية، أول الأسبوع السبت
class MonthGrid extends StatelessWidget {
  final int year, month;
  final Widget Function(int day) cell;
  const MonthGrid({super.key, required this.year, required this.month, required this.cell});

  @override
  Widget build(BuildContext context) {
    final count = DateTime(year, month + 1, 0).day;
    final offset = (DateTime(year, month, 1).weekday + 1) % 7;
    return Column(children: [
      Row(children: [
        for (final w in ['سبت', 'أحد', 'اثن', 'ثلا', 'أربع', 'خمي', 'جمعة'])
          Expanded(
              child: Center(child: Text(w, style: const TextStyle(fontSize: 13, color: C.mute)))),
      ]),
      const SizedBox(height: 6),
      GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 7, mainAxisExtent: 84, mainAxisSpacing: 4, crossAxisSpacing: 4),
        itemCount: offset + count,
        itemBuilder: (_, i) => i < offset ? const SizedBox() : cell(i - offset + 1),
      ),
    ]);
  }
}

// محتوى مربع اليوم: رقم اليوم ثم السورة والآيات
class DayContent extends StatelessWidget {
  final int day;
  final WirdInfo? info;
  final Color color;
  const DayContent({super.key, required this.day, required this.info, required this.color});

  Widget _fit(String text, double size) => FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(text, maxLines: 1, style: TextStyle(fontSize: size, color: color)));

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(2),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          _fit(arDigits('$day'), 16),
          if (info != null) _fit(info!.surah, 13),
          if (info != null) _fit(info!.range, 11),
        ]),
      );
}

class ArchivePage extends StatefulWidget {
  const ArchivePage({super.key});
  @override
  State<ArchivePage> createState() => _ArchivePageState();
}

class _ArchivePageState extends State<ArchivePage> {
  late int y, m, d; // الشهر المعروض واليوم المختار
  late String selected;
  List tracks = [];
  String status = '';
  bool loading = true;
  int _req = 0; // لتجاهل رد قديم إذا غيّر المستخدم اليوم بسرعة
  final _result = GlobalKey();

  @override
  void initState() {
    super.initState();
    final n = DateTime.now();
    y = n.year;
    m = n.month;
    d = n.day;
    selected = dayKey(n);
    loadInfo();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final req = ++_req;
    final k = selected;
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

  Future<void> _pick(int day) async {
    setState(() {
      d = day;
      selected = dayKey(DateTime(y, m, day));
    });
    await _load();
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final c = _result.currentContext;
      if (c != null) Scrollable.ensureVisible(c, duration: const Duration(milliseconds: 300));
    });
  }

  void _move(int step) => setState(() {
        final n = DateTime(y, m + step);
        y = n.year;
        m = n.month;
      });

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final canNext = y < now.year || (y == now.year && m < now.month);
    final canPrev = y > firstArchiveYear || m > 1;
    return Scaffold(
      appBar: AppBar(title: const Text('ورد يوم سابق')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            TextButton(
                onPressed: canPrev ? () => _move(-1) : null, child: const Text('السابق')),
            Expanded(
              child: Text(arDigits('${arabicMonths[m - 1]} $y'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 22, color: C.gold)),
            ),
            TextButton(onPressed: canNext ? () => _move(1) : null, child: const Text('التالي')),
          ]),
          const SizedBox(height: 10),
          ValueListenableBuilder<Map<String, String>>(
            valueListenable: infoNotifier,
            builder: (_, all, __) => MonthGrid(
              year: y,
              month: m,
              cell: (i) {
                final k = dayKey(DateTime(y, m, i));
                final future = k.compareTo(dayKey(now)) > 0;
                final isSel = k == selected;
                final info = parseInfo(all[k]);
                return InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: future ? null : () => _pick(i),
                  child: Container(
                    decoration: BoxDecoration(
                      color: isSel ? C.gold : C.card,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: info != null ? C.gold : C.line),
                    ),
                    child: DayContent(
                        day: i,
                        info: info,
                        color: isSel ? C.bg : (future ? C.line : C.ink)),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 16),
          Column(key: _result, children: [
            Text(arDate(DateTime.parse(selected)),
                style: const TextStyle(fontSize: 16, color: C.mute)),
            const SizedBox(height: 10),
            if (loading)
              const Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator())
            else if (tracks.isEmpty)
              Padding(
                  padding: const EdgeInsets.all(20),
                  child: Text(status,
                      textAlign: TextAlign.center, style: const TextStyle(fontSize: 16)))
            else
              TrackList(key: ValueKey(selected), day: selected, tracks: tracks),
          ]),
        ]),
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
    infoNotifier.addListener(_refresh);
    loadInfo();
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    logNotifier.removeListener(_load);
    infoNotifier.removeListener(_refresh);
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

  void _refresh() {
    if (mounted) setState(() {});
  }

  Widget _stat(String label, int n, Color color) => Expanded(
        child: Column(children: [
          Text(arDigits('$n'),
              style: TextStyle(fontSize: 32, fontWeight: FontWeight.bold, color: color)),
          Text(label, style: const TextStyle(fontSize: 15, color: C.mute)),
        ]),
      );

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
    Widget cell(int i) {
      final isDone = done.contains(i);
      final isMissed = missed.contains(i);
      return Container(
        decoration: BoxDecoration(
          color: isDone ? C.gold : C.card,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
              color: isMissed ? missedColor : (i == now.day ? C.ink : C.line),
              width: isMissed || i == now.day ? 2 : 1),
        ),
        child: DayContent(
            day: i,
            info: parseInfo(infoNotifier.value[dayKey(DateTime(now.year, now.month, i))]),
            color: isDone ? C.bg : (isMissed ? missedColor : C.ink)),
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
              MonthGrid(year: now.year, month: now.month, cell: cell),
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
