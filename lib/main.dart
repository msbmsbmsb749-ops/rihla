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
                icon: Icon(store.isDone(h) ? Icons.check_circle : Icons.circle_outlined
