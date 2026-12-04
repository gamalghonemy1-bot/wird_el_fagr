import 'dart:convert';
import 'dart:io';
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
  fullScreenIntent: true,
  category: AndroidNotificationCategory.alarm,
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
Future<void> _zs(int id, String title, String body, tz.TZDateTime t,
    {bool repeatDaily = false}) async {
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
        matchDateTimeComponents: repeatDaily ? DateTimeComponents.time : null,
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
  final h = p.getInt('h') ?? 6, m = p.getInt('m') ?? 0;
  final doneDay = p.getString('done');
  final now = tz.TZDateTime.now(tz.local);
  for (var d = 0; d < 7; d++) {
    final base = tz.TZDateTime(tz.local, now.year, now.month, now.day + d, h, m);
    for (var k = 0; k < 5; k++) {
      final t = base.add(Duration(hours: 2 * k));
      if (!t.isAfter(now)) continue;
      if (dayKey(t) == doneDay) continue;
      await _zs(
        d * 10 + k,
        'وردك اليومي',
        k == 0 ? 'هل راجعت وردك اليومي؟' : 'تذكير: هل راجعت وردك اليومي؟',
        t,
      );
    }
  }

  // تأجيل «لاحقًا» يجب أن يبقى حتى لو أُعيدت الجدولة (cancelAll يمسحه)
  final pp = p.getInt('pp');
  if (pp != null && pp > now.millisecondsSinceEpoch && dayKey(now) != doneDay) {
    await _zs(900, 'وردك اليومي', postponedBody,
        tz.TZDateTime.fromMillisecondsSinceEpoch(tz.local, pp));
  }

  // بعد نافذة الأيام السبعة: تذكير يومي متكرر حتى لو لم يُفتح التطبيق أسبوعًا
  final next = tz.TZDateTime(tz.local, now.year, now.month, now.day + 7, h, m);
  for (var k = 0; k < 5; k++) {
    await _zs(
      700 + k,
      'وردك اليومي',
      k == 0 ? 'هل راجعت وردك اليومي؟' : 'تذكير: هل راجعت وردك اليومي؟',
      next.add(Duration(hours: 2 * k)),
      repeatDaily: true,
    );
  }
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
  if (base == null) {
    throw 'لم يُضبط عنوان الاستضافة (CONFIG_URL أو AUDIO_BASE_URL في إعدادات البناء).';
  }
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
  try {
    final p = await SharedPreferences.getInstance();
    if (p.getBool('fsAsked') != true) {
      await p.setBool('fsAsked', true);
      await a?.requestFullScreenIntentPermission();
    }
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
          colorSchemeSeed: const Color(0xFF1B6B5A),
          scaffoldBackgroundColor: const Color(0xFFFAF7F0),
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
    final style = const EdgeInsets.symmetric(vertical: 18);
    final child = Text(text, textAlign: TextAlign.center, style: const TextStyle(fontSize: 19));
    return SizedBox(
      width: double.infinity,
      child: filled
          ? FilledButton(
              onPressed: onTap,
              style: FilledButton.styleFrom(padding: style),
              child: child)
          : OutlinedButton(
              onPressed: onTap,
              style: OutlinedButton.styleFrom(padding: style),
              child: child),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ask = stage == 'ask';
    final showText = ask ? mode != 'sound' : true;
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: cs.primaryContainer,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(ask && mode == 'sound' ? Icons.volume_up : Icons.menu_book,
                  size: 96, color: cs.primary),
              const SizedBox(height: 28),
              if (showText)
                Text(
                  ask ? 'هل راجعت وردك اليومي؟' : 'هل تود المراجعة الآن؟',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 30, fontWeight: FontWeight.bold),
                )
              else
                const Text('وردك اليومي',
                    style: TextStyle(fontSize: 26, fontWeight: FontWeight.bold)),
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
  bool done = false;
  List<MapEntry<String, bool>> log = [];

  @override
  void initState() {
    super.initState();
    cleanupOldDays();
    _load();
  }

  Future<void> _loadLog() async {
    final p = await SharedPreferences.getInstance();
    final days = (p.getStringList('doneDays') ?? <String>[]).toSet();
    final today = DateTime.now();
    final first = p.getString('first') ?? dayKey(today);
    final out = <MapEntry<String, bool>>[];
    for (var i = 0; i < 30; i++) {
      final k = dayKey(DateTime(today.year, today.month, today.day - i));
      if (k.compareTo(first) < 0) break;
      out.add(MapEntry(k, days.contains(k) || (i == 0 && p.getString('done') == k)));
    }
    log = out;
    if (mounted) setState(() {});
  }

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    final key = dayKey(DateTime.now());
    done = p.getString('done') == key;
    await _loadLog();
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
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('سجل الإنجاز',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          for (final e in log)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(children: [
                Text(e.key, style: const TextStyle(fontSize: 16)),
                const Spacer(),
                Icon(e.value ? Icons.check_circle : Icons.cancel,
                    size: 20, color: e.value ? Colors.green : Colors.red.shade400),
                const SizedBox(width: 6),
                Text(e.value ? 'تم' : 'لم يتم',
                    style: TextStyle(
                        fontSize: 16,
                        color: e.value ? Colors.green.shade700 : Colors.red.shade400)),
              ]),
            ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tracks = (data?['tracks'] as List?) ?? [];
    return Scaffold(
      appBar: AppBar(
        title: const Text('ورد اليوم'),
        centerTitle: true,
        backgroundColor: Colors.transparent,
        actions: [
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => Navigator.push(
                context, MaterialPageRoute(builder: (_) => const SettingsPage())),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (data == null)
            Padding(
                padding: const EdgeInsets.all(20),
                child: Text(status,
                    textAlign: TextAlign.center, style: const TextStyle(fontSize: 16))),
          if (tracks.isNotEmpty) TrackList(day: dayKey(DateTime.now()), tracks: tracks),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: done ? null : _markDone,
            style: FilledButton.styleFrom(padding: const EdgeInsets.all(16)),
            child: Text(done ? 'تم تسجيل وردك اليوم ✓' : doneText,
                textAlign: TextAlign.center, style: const TextStyle(fontSize: 17)),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () => Navigator.push(
                context, MaterialPageRoute(builder: (_) => const ArchivePage())),
            icon: const Icon(Icons.history),
            label: const Text('ورد يوم سابق', style: TextStyle(fontSize: 17)),
            style: OutlinedButton.styleFrom(padding: const EdgeInsets.all(16)),
          ),
          const SizedBox(height: 16),
          _logCard(),
          const SizedBox(height: 24),
        ],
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
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(children: [
              ListTile(
                title: Text(t['title'], style: const TextStyle(fontSize: 20)),
                trailing: preparingKey == t['key']
                    ? const SizedBox(
                        width: 44,
                        height: 44,
                        child: Padding(
                            padding: EdgeInsets.all(8),
                            child: CircularProgressIndicator(strokeWidth: 3)))
                    : IconButton(
                        iconSize: 44,
                        icon: Icon(playing ? Icons.pause_circle : Icons.play_circle),
                        onPressed: preparingKey != null ? null : () => _toggle(t),
                      ),
              ),
              if (isCur)
                StreamBuilder<Duration>(
                  stream: player.positionStream,
                  builder: (c, ps) {
                    final dur = player.duration?.inMilliseconds ?? 0;
                    final pos = ps.data?.inMilliseconds ?? 0;
                    return LinearProgressIndicator(value: dur > 0 ? (pos / dur).clamp(0.0, 1.0) : 0);
                  },
                ),
            ]),
          ),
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
  TimeOfDay t = const TimeOfDay(hour: 6, minute: 0);
  String mode = 'both';

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      setState(() {
        t = TimeOfDay(hour: p.getInt('h') ?? 6, minute: p.getInt('m') ?? 0);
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
            title: const Text('وقت بدء التذكير اليومي'),
            subtitle: Text(t.format(context)),
            trailing: const Icon(Icons.access_time),
            onTap: () async {
              final r = await showTimePicker(context: context, initialTime: t);
              if (r == null) return;
              final p = await SharedPreferences.getInstance();
              await p.setInt('h', r.hour);
              await p.setInt('m', r.minute);
              await scheduleAll();
              setState(() => t = r);
            },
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
