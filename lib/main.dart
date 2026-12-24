import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

const kPrimary = Color(0xFF6C5CE7);
const kCoral = Color(0xFFFF7675);
const kMint = Color(0xFF55EFC4);
const kBg = Color(0xFFF8F9FD);

const tips = [
  'ابدأ صغيرًا: خمس دقائق يوميًا أفضل من ساعة لا تتكرر.',
  'اربط العادة الجديدة بعادة قديمة، مثل القراءة بعد صلاة الفجر.',
  'ضع الكتاب في مكان تراه، وأبعد الهاتف عن سرير النوم.',
  'لا تقطع السلسلة مرتين متتاليتين.',
  'اشرب كوب ماء فور استيقاظك.',
  'اكتب ثلاثة أشياء تشكر الله عليها قبل النوم.',
  'أنجز أصعب مهمة في أول يومك.',
  'المشي القصير يجدد تركيزك.',
  'نم في وقت ثابت لتستيقظ بنشاط.',
  'قارن نفسك بنفسك أمس، لا بغيرك.',
];

const periods = ['الصباح', 'الظهيرة', 'المساء'];

int currentPeriod() {
  final h = DateTime.now().hour;
  return h < 12 ? 0 : (h < 17 ? 1 : 2);
}

String dayKey(DateTime d) => '${d.year}-${d.month}-${d.day}';

// Calendar arithmetic, safe across daylight saving changes.
DateTime daysAgo(int n) {
  final t = DateTime.now();
  return DateTime(t.year, t.month, t.day - n);
}

class Habit {
  final String id, title, emoji, unit, tip;
  final int goal, period;
  Habit(this.id, this.title, this.emoji, this.goal, this.unit, this.period, this.tip);

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'emoji': emoji,
        'goal': goal,
        'unit': unit,
        'period': period,
        'tip': tip,
      };

  factory Habit.fromJson(Map<String, dynamic> j) =>
      Habit(j['id'], j['title'], j['emoji'], j['goal'], j['unit'], j['period'], j['tip']);
}

List<Habit> defaultHabits() => [
      Habit('read', 'اقرأ كتابًا', '📚', 20, 'دقيقة', 2, 'اختر كتابًا تحبه، وابدأ بصفحتين إن شعرت بالكسل.'),
      Habit('sport', 'تمارين رياضية', '🏃', 30, 'دقيقة', 0, 'ابدأ بإحماء خفيف خمس دقائق.'),
      Habit('water', 'اشرب الماء', '💧', 8, 'كوب', 1, 'ضع قارورة ماء أمامك طوال اليوم.'),
      Habit('learn', 'تعلّم مهارة', '🧠', 15, 'دقيقة', 1, 'ركّز على مهارة واحدة لمدة شهر.'),
      Habit('plan', 'خطط ليوم الغد', '📝', 1, 'مرة', 2, 'اكتب أهم ثلاث مهام فقط.'),
    ];

class Store extends ChangeNotifier {
  late SharedPreferences prefs;
  List<Habit> habits = [];
  Map<String, dynamic> progress = {}; // day -> {habitId: amount}
  Map<String, dynamic> done = {}; // day -> {habitId: hour}
  Set<String> badges = {};
  String name = '';
  bool dark = false;
  bool seenIntro = false;

  Future<void> load() async {
    prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('data');
    if (raw == null) {
      habits = defaultHabits();
      return;
    }
    final j = jsonDecode(raw);
    habits = (j['habits'] as List).map((e) => Habit.fromJson(e)).toList();
    progress = Map<String, dynamic>.from(j['progress']);
    done = Map<String, dynamic>.from(j['done']);
    badges = Set<String>.from(j['badges']);
    name = j['name'];
    dark = j['dark'];
    seenIntro = j['seenIntro'];
  }

  void save() {
    prefs.setString(
        'data',
        jsonEncode({
          'habits': habits.map((h) => h.toJson()).toList(),
          'progress': progress,
          'done': done,
          'badges': badges.toList(),
          'name': name,
          'dark': dark,
          'seenIntro': seenIntro,
        }));
    notifyListeners();
  }

  String get today => dayKey(DateTime.now());

  double amount(Habit h) => ((progress[today]?[h.id] ?? 0) as num).toDouble();
  double percent(Habit h) => (amount(h) / h.goal).clamp(0.0, 1.0).toDouble();
  bool isDone(Habit h) => done[today]?[h.id] != null;
  int get doneToday => habits.where(isDone).length;
  double get dayPercent =>
      habits.isEmpty ? 0 : habits.map(percent).reduce((a, b) => a + b) / habits.length;

  /// Returns true when this change completes the habit.
  bool add(Habit h, double delta) {
    final wasDone = isDone(h);
    final value = (amount(h) + delta).clamp(0.0, h.goal.toDouble()).toDouble();
    final p = Map<String, dynamic>.from(progress[today] ?? {});
    p[h.id] = value;
    progress[today] = p;
    final d = Map<String, dynamic>.from(done[today] ?? {});
    if (value >= h.goal - 0.001) {
      d[h.id] ??= DateTime.now().hour;
    } else {
      d.remove(h.id);
    }
    done[today] = d;
    _updateBadges();
    save();
    return !wasDone && isDone(h);
  }

  int countOn(DateTime d) => (done[dayKey(d)] as Map?)?.length ?? 0;
  double rateOn(DateTime d) => habits.isEmpty ? 0 : min(1.0, countOn(d) / habits.length);
  int get total => done.values.fold(0, (s, v) => s + (v as Map).length);

  int get streak {
    var i = countOn(daysAgo(0)) > 0 ? 0 : 1;
    var n = 0;
    while (countOn(daysAgo(i)) > 0) {
      n++;
      i++;
    }
    return n;
  }

  double rate30(Habit h) {
    var n = 0;
    for (var i = 0; i < 30; i++) {
      if (done[dayKey(daysAgo(i))]?[h.id] != null) n++;
    }
    return n / 30;
  }

  String get bestTime {
    final c = [0, 0, 0];
    for (final day in done.values) {
      for (final hour in (day as Map).values) {
        c[hour < 12 ? 0 : (hour < 17 ? 1 : 2)]++;
      }
    }
    if (c.every((x) => x == 0)) return 'أنجز أول مهمة لتظهر إحصائياتك.';
    return 'أفضل وقت لك هو ${periods[c.indexOf(c.reduce(max))]}.';
  }

  void _updateBadges() {
    if (total >= 1) badges.add('first');
    if (habits.isNotEmpty && doneToday == habits.length) badges.add('fullday');
    if (streak >= 3) badges.add('s3');
    if (streak >= 7) badges.add('s7');
    if (streak >= 30) badges.add('s30');
    if (total >= 50) badges.add('t50');
  }
}

final store = Store();

const badgeInfo = {
  'first': ['🌱', 'أول خطوة'],
  'fullday': ['🏆', 'يوم كامل'],
  's3': ['🔥', '٣ أيام متواصلة'],
  's7': ['⭐', 'أسبوع كامل'],
  's30': ['👑', 'شهر من الالتزام'],
  't50': ['💎', '٥٠ إنجازًا'],
};

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await store.load();
  runApp(const App());
}

ThemeData theme(Brightness b) {
  final isDark = b == Brightness.dark;
  return ThemeData(
    useMaterial3: true,
    fontFamily: 'Cairo',
    brightness: b,
    colorScheme: ColorScheme.fromSeed(seedColor: kPrimary, brightness: b).copyWith(
      primary: kPrimary,
      onPrimary: Colors.white,
      surface: isDark ? const Color(0xFF15141F) : kBg,
    ),
    scaffoldBackgroundColor: isDark ? const Color(0xFF15141F) : kBg,
  );
}

class App extends StatelessWidget {
  const App({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) => MaterialApp(
        title: 'رحلة',
        debugShowCheckedModeBanner: false,
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: theme(Brightness.light),
        darkTheme: theme(Brightness.dark),
        themeMode: store.dark ? ThemeMode.dark : ThemeMode.light,
        home: store.seenIntro ? const Shell() : const Intro(),
      ),
    );
  }
}

class SoftCard extends StatelessWidget {
  final Widget child;
  final Color? color;
  final VoidCallback? onTap;
  const SoftCard({super.key, required this.child, this.color, this.onTap});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          boxShadow: [
            BoxShadow(color: kPrimary.withValues(alpha: 0.08), blurRadius: 18, offset: const Offset(0, 6)),
          ],
        ),
        child: Material(
          color: color ?? (isDark ? const Color(0xFF211F30) : Colors.white),
          borderRadius: BorderRadius.circular(22),
          child: InkWell(
            borderRadius: BorderRadius.circular(22),
            onTap: onTap,
            child: Padding(padding: const EdgeInsets.all(16), child: child),
          ),
        ),
      ),
    );
  }
}

const h1 = TextStyle(fontSize: 26, fontWeight: FontWeight.bold);
const h2 = TextStyle(fontSize: 18, fontWeight: FontWeight.bold);
const small = TextStyle(fontSize: 13, color: Colors.grey);

class Intro extends StatefulWidget {
  const Intro({super.key});

  @override
  State<Intro> createState() => _IntroState();
}

class _IntroState extends State<Intro> with SingleTickerProviderStateMixin {
  late final AnimationController wave =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 700))..repeat(reverse: true);
  final pages = PageController();
  final nameField = TextEditingController();
  int page = 0;

  static const slides = [
    ['مرحبًا بك في رحلة', 'رفيقك لتطوير ذاتك خطوة بخطوة.'],
    ['مهام صغيرة، أثر كبير', 'قراءة ورياضة وتعلّم، مع نصيحة لكل مهمة.'],
    ['تابع تقدمك', 'إحصائيات وشارات تحفزك على الاستمرار.'],
  ];

  @override
  void dispose() {
    wave.dispose();
    pages.dispose();
    nameField.dispose();
    super.dispose();
  }

  void next() {
    if (page < 2) {
      pages.nextPage(duration: const Duration(milliseconds: 350), curve: Curves.easeOut);
    } else {
      store.name = nameField.text.trim();
      store.seenIntro = true;
      store.save();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(children: [
            Expanded(
              child: PageView.builder(
                controller: pages,
                itemCount: 3,
                onPageChanged: (i) => setState(() => page = i),
                itemBuilder: (context, i) => Center(
                  child: SingleChildScrollView(
                    child: Column(children: [
                      Stack(clipBehavior: Clip.none, children: [
                        const Text('🐣', style: TextStyle(fontSize: 110)),
                        Positioned(
                          top: 0,
                          left: -30,
                          child: RotationTransition(
                            turns: Tween(begin: -0.05, end: 0.08).animate(wave),
                            child: const Text('👋', style: TextStyle(fontSize: 46)),
                          ),
                        ),
                      ]),
                      const SizedBox(height: 24),
                      Text(slides[i][0], style: h1, textAlign: TextAlign.center),
                      const SizedBox(height: 8),
                      Text(slides[i][1], style: const TextStyle(fontSize: 16), textAlign: TextAlign.center),
                      if (i == 2) ...[
                        const SizedBox(height: 20),
                        TextField(
                          controller: nameField,
                          textAlign: TextAlign.center,
                          decoration: InputDecoration(
                            hintText: 'ما اسمك؟ (اختياري)',
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(20)),
                          ),
                        ),
                      ],
                    ]),
                  ),
                ),
              ),
            ),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              for (var i = 0; i < 3; i++)
                AnimatedContainer(
                  duration: const Duration(milliseconds: 250),
                  margin: const EdgeInsets.all(4),
                  width: i == page ? 24 : 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: i == page ? kPrimary : Colors.grey.shade400,
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
            ]),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              height: 56,
              child: FilledButton(
                style: FilledButton.styleFrom(backgroundColor: kCoral),
                onPressed: next,
                child: Text(page == 2 ? 'ابدأ' : 'التالي', style: h2),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

class Shell extends StatefulWidget {
  const Shell({super.key});

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> with WidgetsBindingObserver {
  int tab = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Refresh when the app comes back, in case the day changed.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) setState(() {});
  }

  Widget navButton(IconData icon, String label, int i) {
    final color = tab == i ? kPrimary : Colors.grey;
    return Expanded(
      child: InkWell(
        onTap: () => setState(() => tab = i),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, color: color),
          Text(label, style: TextStyle(fontSize: 11, color: color)),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final views = [const Home(), const Stats(), const Challenges(), const Profile()];
        return Scaffold(
          body: SafeArea(child: views[tab]),
          floatingActionButtonLocation: FloatingActionButtonLocation.centerDocked,
          floatingActionButton: FloatingActionButton(
            backgroundColor: kCoral,
            foregroundColor: Colors.white,
            shape: const CircleBorder(),
            tooltip: 'إضافة عادة',
            onPressed: () => showModalBottomSheet(
                context: context, isScrollControlled: true, builder: (_) => const AddHabit()),
            child: const Icon(Icons.add, size: 30),
          ),
          bottomNavigationBar: BottomAppBar(
            shape: const CircularNotchedRectangle(),
            height: 72,
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(children: [
              navButton(Icons.home_rounded, 'الرئيسية', 0),
              navButton(Icons.bar_chart_rounded, 'الإحصائيات', 1),
              const SizedBox(width: 72),
              navButton(Icons.flag_rounded, 'التحديات', 2),
              navButton(Icons.person_rounded, 'ملفي', 3),
            ]),
          ),
        );
      },
    );
  }
}

class Home extends StatelessWidget {
  const Home({super.key});

  // Keeps the screen's context alive: the card that was tapped may be rebuilt.
  void complete(BuildContext context, Habit h) {
    if (store.add(h, h.goal.toDouble())) celebrate(context);
  }

  void open(BuildContext context, Habit h) async {
    final completed = await showModalBottomSheet<bool>(
        context: context, isScrollControlled: true, builder: (_) => HabitSheet(habit: h));
    if (completed == true && context.mounted) celebrate(context);
  }

  @override
  Widget build(BuildContext context) {
    final hour = DateTime.now().hour;
    final greeting = hour < 12 ? 'صباح الخير' : 'مساء الخير';
    final undone = store.habits.where((h) => !store.isDone(h)).toList();
    final now = currentPeriod();
    Habit? current;
    if (undone.isNotEmpty) {
      current = undone.firstWhere((h) => h.period == now, orElse: () => undone.first);
    }
    final p = store.dayPercent;
    final tip = tips[DateTime.now().day % tips.length];

    return ListView(padding: const EdgeInsets.fromLTRB(20, 20, 20, 90), children: [
      Row(children: [
        Expanded(
          child: Text('$greeting${store.name.isEmpty ? '' : ' يا ${store.name}'} ${hour < 12 ? '☀️' : '🌙'}',
              style: h1),
        ),
        Text('🔥 ${store.streak}', style: h2),
      ]),
      const SizedBox(height: 16),
      if (current != null)
        SoftCard(
          color: kPrimary,
          onTap: () => open(context, current!),
          child: Row(children: [
            Text(current.emoji, style: const TextStyle(fontSize: 44)),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('مهمتك الآن', style: TextStyle(color: Colors.white70)),
                Text(current.title, style: h1.copyWith(color: Colors.white)),
                Text(current.tip, style: const TextStyle(fontSize: 13, color: Colors.white)),
              ]),
            ),
          ]),
        )
      else
        SoftCard(
          child: Center(
              child: Text(store.habits.isEmpty ? 'أضف عادتك الأولى بزر +' : 'أنجزت كل مهام اليوم 🎉', style: h2)),
        ),
      Center(
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: p),
          duration: const Duration(milliseconds: 700),
          curve: Curves.easeOutCubic,
          builder: (context, v, _) => Container(
            margin: const EdgeInsets.all(14),
            width: 150,
            height: 150,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              boxShadow: [if (p >= 1) BoxShadow(color: kMint.withValues(alpha: 0.6), blurRadius: 30)],
              color: Theme.of(context).scaffoldBackgroundColor,
            ),
            child: Stack(fit: StackFit.expand, children: [
              CircularProgressIndicator(
                value: v,
                strokeWidth: 12,
                strokeCap: StrokeCap.round,
                color: p >= 1 ? kMint : kPrimary,
                backgroundColor: kPrimary.withValues(alpha: 0.12),
              ),
              Center(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text('${(v * 100).floor()}%', style: h1),
                  Text('${store.doneToday} من ${store.habits.length}', style: small),
                ]),
              ),
            ]),
          ),
        ),
      ),
      SoftCard(child: Text('💡 نصيحة اليوم: $tip')),
      const Text('عاداتي', style: h2),
      const Text('اضغط للتفاصيل، أو اسحب البطاقة للإنجاز', style: small),
      const SizedBox(height: 10),
      for (final h in store.habits)
        Dismissible(
          key: ValueKey(h.id),
          confirmDismiss: (_) async {
            complete(context, h);
            return false;
          },
          background: const Center(child: Icon(Icons.check_circle, color: kMint, size: 36)),
          child: SoftCard(
            onTap: () => open(context, h),
            child: Row(children: [
              Text(h.emoji, style: const TextStyle(fontSize: 32)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(h.title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                  Text('${store.amount(h).floor()} / ${h.goal} ${h.unit}  •  ${(store.percent(h) * 100).floor()}%',
                      style: small),
                  const SizedBox(height: 6),
                  LinearProgressIndicator(
                    value: store.percent(h),
                    minHeight: 7,
                    borderRadius: BorderRadius.circular(8),
                    color: store.isDone(h) ? kMint : kPrimary,
                    backgroundColor: kPrimary.withValues(alpha: 0.12),
                  ),
                ]),
              ),
              IconButton(
                tooltip: 'إنجاز',
                onPressed: () => complete(context, h),
                icon: Icon(store.isDone(h) ? Icons.check_circle : Icons.circle_outlined,
                    color: store.isDone(h) ? kMint : Colors.grey, size: 32),
              ),
            ]),
          ),
        ),
    ]);
  }
}

class HabitSheet extends StatefulWidget {
  final Habit habit;
  const HabitSheet({super.key, required this.habit});

  @override
  State<HabitSheet> createState() => _HabitSheetState();
}

class _HabitSheetState extends State<HabitSheet> {
  Timer? timer;
  DateTime? started;

  Habit get h => widget.habit;
  double get running => started == null ? 0 : DateTime.now().difference(started!).inSeconds / 60;

  void stop() {
    final minutes = running;
    timer?.cancel();
    timer = null;
    started = null;
    if (minutes > 0) add(minutes);
    if (mounted) setState(() {});
  }

  void add(double delta) {
    final completed = store.add(h, delta);
    if (completed && mounted) {
      Navigator.pop(context, true);
    } else if (mounted) {
      setState(() {});
    }
  }

  void start() {
    started = DateTime.now();
    timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (store.amount(h) + running >= h.goal) {
        stop();
      } else {
        setState(() {});
      }
    });
    setState(() {});
  }

  @override
  void dispose() {
    timer?.cancel();
    final minutes = running;
    // Save time already spent if the sheet is closed while the timer runs.
    if (minutes > 0) Future.microtask(() => store.add(h, minutes));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final value = min(h.goal.toDouble(), store.amount(h) + running);
    final seconds = (value * 60).round();
    final timed = h.unit == 'دقيقة';
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(children: [
          Text('${h.emoji} ${h.title}', style: h1),
          Text(h.tip, textAlign: TextAlign.center),
          const SizedBox(height: 16),
          Text(
            timed
                ? '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')} / ${h.goal}:00'
                : '${value.floor()} / ${h.goal} ${h.unit}',
            style: h1,
          ),
          const SizedBox(height: 8),
          LinearProgressIndicator(value: value / h.goal, minHeight: 10, borderRadius: BorderRadius.circular(8)),
          const SizedBox(height: 8),
          Text('التزامك في آخر ٣٠ يومًا: ${(store.rate30(h) * 100).round()}%', style: small),
          const SizedBox(height: 16),
          Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.center, children: [
            if (timed && !store.isDone(h))
              FilledButton.icon(
                onPressed: timer == null ? start : stop,
                icon: Icon(timer == null ? Icons.play_arrow : Icons.pause),
                label: Text(timer == null ? 'ابدأ المؤقت' : 'إيقاف'),
              ),
            if (!store.isDone(h)) ...[
              OutlinedButton(
                  onPressed: () => add(timed ? 5 : 1), child: Text(timed ? '+5 دقائق' : '+1 ${h.unit}')),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: kCoral),
                onPressed: () => add(h.goal.toDouble()),
                child: const Text('أنجزتها'),
              ),
            ],
          ]),
          TextButton(
            onPressed: () {
              timer?.cancel();
              timer = null;
              started = null;
              add(-h.goal.toDouble());
            },
            child: const Text('إعادة ضبط اليوم'),
          ),
          TextButton(
            onPressed: () {
              timer?.cancel();
              started = null;
              store.habits.removeWhere((x) => x.id == h.id);
              store.save();
              Navigator.pop(context);
            },
            child: const Text('حذف العادة', style: TextStyle(color: kCoral)),
          ),
        ]),
      ),
    );
  }
}

class AddHabit extends StatefulWidget {
  const AddHabit({super.key});

  @override
  State<AddHabit> createState() => _AddHabitState();
}

class _AddHabitState extends State<AddHabit> {
  final title = TextEditingController();
  final goal = TextEditingController(text: '20');
  String emoji = '⭐', unit = 'دقيقة';
  int period = 0;

  @override
  void dispose() {
    title.dispose();
    goal.dispose();
    super.dispose();
  }

  Widget choices<T>(List<T> values, T selected, String Function(T) label, void Function(T) pick) => Wrap(
        spacing: 8,
        children: [
          for (final v in values)
            ChoiceChip(label: Text(label(v)), selected: v == selected, onSelected: (_) => setState(() => pick(v))),
        ],
      );

  void submit() {
    final n = int.tryParse(goal.text.trim()) ?? 0;
    if (title.text.trim().isEmpty || n <= 0) {
      HapticFeedback.vibrate();
      return;
    }
    store.habits.add(Habit(DateTime.now().microsecondsSinceEpoch.toString(), title.text.trim(), emoji, n, unit,
        period, 'خطوة صغيرة كل يوم تصنع فرقًا كبيرًا.'));
    store.save();
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(24, 24, 24, 24 + MediaQuery.of(context).viewInsets.bottom),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Text('عادة جديدة', style: h2),
        TextField(controller: title, decoration: const InputDecoration(labelText: 'اسم العادة')),
        TextField(
            controller: goal,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'الهدف اليومي (رقم بالإنجليزية)')),
        const SizedBox(height: 12),
        choices(['⭐', '📚', '🏃', '💧', '🧘', '📖', '💻', '😴'], emoji, (v) => v, (v) => emoji = v),
        choices(['دقيقة', 'مرة', 'صفحة', 'كوب'], unit, (v) => v, (v) => unit = v),
        choices([0, 1, 2], period, (v) => periods[v], (v) => period = v),
        const SizedBox(height: 12),
        SizedBox(width: double.infinity, child: FilledButton(onPressed: submit, child: const Text('إضافة'))),
      ]),
    );
  }
}

void celebrate(BuildContext context) {
  HapticFeedback.mediumImpact();
  final all = store.habits.isNotEmpty && store.doneToday == store.habits.length;
  const messages = ['ممتاز! استمر 💪', 'رائع! خطوة جديدة نحو هدفك', 'أحسنت! أنت أفضل من أمس'];
  final message = all
      ? 'أكملت كل مهام اليوم!\nحصلت على شارة "يوم كامل" 🏆'
      : '${messages[Random().nextInt(messages.length)]}\nأيامك المتتالية: ${store.streak} 🔥';
  showDialog(context: context, builder: (_) => Celebration(message: message));
}

class Celebration extends StatefulWidget {
  final String message;
  const Celebration({super.key, required this.message});

  @override
  State<Celebration> createState() => _CelebrationState();
}

class _CelebrationState extends State<Celebration> with SingleTickerProviderStateMixin {
  late final AnimationController c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1600))..forward();

  @override    
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(children: [
      Center(
        child: Dialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              ScaleTransition(
                scale: CurvedAnimation(parent: c, curve: Curves.elasticOut),
                child: const Icon(Icons.check_circle, color: kMint, size: 100),
              ),
              const SizedBox(height: 12),
              Text(widget.message, textAlign: TextAlign.center, style: h2),
              const SizedBox(height: 12),
              FilledButton(onPressed: () => Navigator.pop(context), child: const Text('متابعة')),
            ]),
          ),
        ),
      ),
      Positioned.fill(
        child: IgnorePointer(
          child: AnimatedBuilder(animation: c, builder: (_, __) => CustomPaint(painter: Confetti(c.value))),
        ),
      ),
    ]);
  }
}

class Confetti extends CustomPainter {
  final double t;
  Confetti(this.t);

  @override
  void paint(Canvas canvas, Size size) {
    final random = Random(7);
    const colors = [kPrimary, kCoral, kMint, Colors.amber];
    for (var i = 0; i < 70; i++) {
      final x = random.nextDouble() * size.width;
      final y = -40 + t * size.height * (0.5 + random.nextDouble() * 0.7);
      final paint = Paint()..color = colors[i % 4].withValues(alpha: (1 - t).clamp(0.0, 1.0).toDouble());
      canvas.drawCircle(Offset(x + sin(t * 8 + i) * 14, y), 3 + random.nextDouble() * 4, paint);
    }
  }

  @override
  bool shouldRepaint(Confetti old) => old.t != t;
}

class Stats extends StatelessWidget {
  const Stats({super.key});

  @override
  Widget build(BuildContext context) {
    const dayNames = ['ن', 'ث', 'ر', 'خ', 'ج', 'س', 'ح']; // Monday first
    final week = [for (var i = 6; i >= 0; i--) daysAgo(i)];
    return ListView(padding: const EdgeInsets.fromLTRB(20, 20, 20, 90), children: [
      const Text('الإحصائيات', style: h1),
      const SizedBox(height: 12),
      SoftCard(child: Text('✨ ${store.bestTime}', style: h2)),
      SoftCard(
        child: Column(children: [
          const Text('آخر ٧ أيام', style: h2),
          const SizedBox(height: 12),
          SizedBox(
            height: 150,
            child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              for (final d in week)
                Expanded(
                  child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                    Text('${store.countOn(d)}', style: small),
                    Container(
                      height: 6 + 90 * store.rateOn(d),
                      margin: const EdgeInsets.symmetric(horizontal: 6),
                      decoration: BoxDecoration(color: kPrimary, borderRadius: BorderRadius.circular(8)),
                    ),
                    Text(dayNames[d.weekday - 1], style: small),
                  ]),
                ),
            ]),
          ),
        ]),
      ),
      SoftCard(
        child: Column(children: [
          const Text('خريطة الالتزام (٥ أسابيع)', style: h2),
          const SizedBox(height: 12),
          GridView.count(
            crossAxisCount: 7,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 6,
            crossAxisSpacing: 6,
            children: [
              for (var i = 34; i >= 0; i--)
                Container(
                  decoration: BoxDecoration(
                    color: kPrimary.withValues(alpha: 0.1 + 0.9 * store.rateOn(daysAgo(i))),
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
            ],
          ),
        ]),
      ),
      SoftCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('كل مهمة (آخر ٣٠ يومًا)', style: h2),
          for (final h in store.habits) ...[
            const SizedBox(height: 10),
            Text('${h.emoji} ${h.title}  ${(store.rate30(h) * 100).round()}%'),
            LinearProgressIndicator(value: store.rate30(h), minHeight: 8, borderRadius: BorderRadius.circular(8)),
          ],
        ]),
      ),
    ]);
  }
}

class Challenges extends StatelessWidget {
  const Challenges({super.key});

  Widget challenge(String emoji, String title, int value, int goal) => SoftCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('$emoji $title', style: h2),
          const SizedBox(height: 8),
          LinearProgressIndicator(
              value: min(1.0, value / goal), minHeight: 9, borderRadius: BorderRadius.circular(8), color: kCoral),
          Text('${min(value, goal)} / $goal', style: small),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    return ListView(padding: const EdgeInsets.fromLTRB(20, 20, 20, 90), children: [
      const Text('التحديات', style: h1),
      const SizedBox(height: 12),
      challenge('🔥', '٧ أيام متتالية', store.streak, 7),
      challenge('👑', '٣٠ يومًا من الالتزام', store.streak, 30),
      challenge('💎', 'أنجز ٥٠ مهمة', store.total, 50),
      challenge('🚀', 'أنجز ٢٠٠ مهمة', store.total, 200),
    ]);
  }
}

class Profile extends StatelessWidget {
  const Profile({super.key});

  @override
  Widget build(BuildContext context) {
    return ListView(padding: const EdgeInsets.fromLTRB(20, 20, 20, 90), children: [
      Text(store.name.isEmpty ? 'ملفي' : store.name, style: h1),
      const SizedBox(height: 12),
      SoftCard(child: Text('🔥 ${store.streak} أيام متتالية   •   ✅ ${store.total} إنجاز')),
      SoftCard(
        child: SwitchListTile(
          title: const Text('الوضع الداكن'),
          value: store.dark,
          onChanged: (v) {
            store.dark = v;
            store.save();
          },
        ),
      ),
      const Text('الشارات', style: h2),
      const SizedBox(height: 10),
      for (final b in badgeInfo.entries)
        Opacity(
          opacity: store.badges.contains(b.key) ? 1 : 0.35,
          child: SoftCard(
            child: Row(children: [
              Text(b.value[0], style: const TextStyle(fontSize: 30)),
              const SizedBox(width: 12),
              Expanded(child: Text(b.value[1])),
              Icon(store.badges.contains(b.key) ? Icons.check_circle : Icons.lock_outline),
            ]),
          ),
        ),
    ]);
  }
}
