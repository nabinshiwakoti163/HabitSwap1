import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await NotificationService.instance.init();
  runApp(const MyApp());
}

/// ===============================
/// NOTIFICATION SERVICE (local)
/// ===============================
class NotificationService {
  NotificationService._();
  static final instance = NotificationService._();
  final _plugin = FlutterLocalNotificationsPlugin();

  Future<void> init() async {
    tz.initializeTimeZones();

    const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
    const iosInit = DarwinInitializationSettings(
      requestAlertPermission: true,
      requestBadgePermission: true,
      requestSoundPermission: true,
    );
    const initSettings =
    InitializationSettings(android: androidInit, iOS: iosInit);

    await _plugin.initialize(initSettings);

    // iOS explicit permission request
    final iosImpl = _plugin.resolvePlatformSpecificImplementation<
        IOSFlutterLocalNotificationsPlugin>();
    await iosImpl?.requestPermissions(alert: true, badge: true, sound: true);


    // Add <uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>
    // in AndroidManifest.xml for Android 13+.
  }

  Future<void> scheduleDaily(
      int id,
      TimeOfDay time, {
        String title = "Mindfulness reminder",
        String body = "Take a few minutes to breathe and reset.",
      }) async {
    final now = tz.TZDateTime.now(tz.local);
    var scheduled = tz.TZDateTime(
      tz.local,
      now.year,
      now.month,
      now.day,
      time.hour,
      time.minute,
    );
    if (scheduled.isBefore(now)) {
      scheduled = scheduled.add(const Duration(days: 1));
    }

    const androidDetails = AndroidNotificationDetails(
      'daily_mindfulness',
      'Daily Mindfulness',
      channelDescription: 'Daily reminder to practice mindfulness',
      importance: Importance.max,
      priority: Priority.high,
    );
    const iosDetails = DarwinNotificationDetails();

    await _plugin.zonedSchedule(
      id,
      title,
      body,
      scheduled,
      const NotificationDetails(android: androidDetails, iOS: iosDetails),
      androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      uiLocalNotificationDateInterpretation:
      UILocalNotificationDateInterpretation.absoluteTime,
      matchDateTimeComponents: DateTimeComponents.time,
    );
  }

  Future<void> cancel(int id) => _plugin.cancel(id);
  Future<void> cancelAll() => _plugin.cancelAll();
}

/// ===============================
/// THEME + ROOT
/// ===============================
class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    final seed = const Color(0xFF6A11CB); // purple/blue vibe
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Headspace-style',
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: seed),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: Colors.white,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
          contentPadding:
          const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        ),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
            minimumSize: const Size.fromHeight(52),
            shape:
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
        ),
      ),
      home: const LoginScreen(),
    );
  }
}

/// ===============================
/// PERSISTED APP STATE
/// ===============================
class AppState extends ChangeNotifier {
  String? goal; // Stress | Sleep | Focus
  int totalMinutes = 0;
  int sessionCount = 0;
  int currentStreak = 0;
  DateTime? lastSessionDate;
  final List<SessionRecord> recent = [];

  // Mood tracking & reminders
  final List<MoodEntry> moodHistory = [];
  TimeOfDay? reminderTime;

  static const _prefsKey = 'app_state_v2';

  Future<void> load() async {
    final sp = await SharedPreferences.getInstance();
    final raw = sp.getString(_prefsKey);
    if (raw == null) return;
    final m = jsonDecode(raw) as Map<String, dynamic>;

    goal = m['goal'];
    totalMinutes = m['totalMinutes'] ?? 0;
    sessionCount = m['sessionCount'] ?? 0;
    currentStreak = m['currentStreak'] ?? 0;
    lastSessionDate = m['lastSessionDate'] != null
        ? DateTime.parse(m['lastSessionDate'])
        : null;

    final list = (m['recent'] as List<dynamic>? ?? []);
    recent
      ..clear()
      ..addAll(list.map((e) => SessionRecord.fromJson(e)));

    final moods = (m['moodHistory'] as List<dynamic>? ?? []);
    moodHistory
      ..clear()
      ..addAll(moods.map(
              (e) => MoodEntry.fromJson(Map<String, dynamic>.from(e as Map))));

    if (m['reminderHour'] != null && m['reminderMinute'] != null) {
      reminderTime =
          TimeOfDay(hour: m['reminderHour'], minute: m['reminderMinute']);
    }
    notifyListeners();
  }

  Future<void> save() async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString(_prefsKey, jsonEncode({
      'goal': goal,
      'totalMinutes': totalMinutes,
      'sessionCount': sessionCount,
      'currentStreak': currentStreak,
      'lastSessionDate': lastSessionDate?.toIso8601String(),
      'recent': recent.map((e) => e.toJson()).toList(),
      'moodHistory': moodHistory.map((e) => e.toJson()).toList(),
      'reminderHour': reminderTime?.hour,
      'reminderMinute': reminderTime?.minute,
    }));
  }

  Future<void> setGoal(String g) async {
    goal = g;
    await save();
    notifyListeners();
  }

  Future<void> completeSession(
      String id, String title, int minutes, String tag) async {
    totalMinutes += minutes;
    sessionCount += 1;

    final today = DateTime.now();
    if (lastSessionDate == null) {
      currentStreak = 1;
    } else {
      final last = DateUtils.dateOnly(lastSessionDate!);
      final nowDay = DateUtils.dateOnly(today);
      final diff = nowDay.difference(last).inDays;
      if (diff == 1) {
        currentStreak += 1;
      } else if (diff > 1) {
        currentStreak = 1;
      }
    }
    lastSessionDate = today;

    recent.insert(
      0,
      SessionRecord(
        id: id,
        title: title,
        minutes: minutes,
        tag: tag,
        completedAt: today,
      ),
    );
    if (recent.length > 20) recent.removeLast();

    await save();
    notifyListeners();
  }

  Future<void> logMood(Mood mood, {String? note}) async {
    moodHistory.insert(0, MoodEntry(mood, DateTime.now(), note: note));
    if (moodHistory.length > 100) moodHistory.removeLast();
    await save();
    notifyListeners();
  }

  Future<void> setReminder(TimeOfDay? t) async {
    reminderTime = t;
    await save();
    notifyListeners();
    if (t == null) {
      await NotificationService.instance.cancel(1001);
    } else {
      await NotificationService.instance.scheduleDaily(
        1001,
        t,
        title: "Mindfulness reminder",
        body:
        "Take a ${goal == 'Sleep' ? 'wind-down' : 'breathing'} break.",
      );
    }
  }

  Future<void> clearAll() async {
    goal = null;
    totalMinutes = 0;
    sessionCount = 0;
    currentStreak = 0;
    lastSessionDate = null;
    recent.clear();
    moodHistory.clear();
    reminderTime = null;
    await NotificationService.instance.cancelAll();
    await save();
    notifyListeners();
  }
}

class SessionRecord {
  final String id;
  final String title;
  final int minutes;
  final String tag; // Stress | Sleep | Focus | Breathing
  final DateTime completedAt;

  SessionRecord({
    required this.id,
    required this.title,
    required this.minutes,
    required this.tag,
    required this.completedAt,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'minutes': minutes,
    'tag': tag,
    'completedAt': completedAt.toIso8601String(),
  };

  factory SessionRecord.fromJson(dynamic j) {
    final m = j as Map<String, dynamic>;
    return SessionRecord(
      id: m['id'],
      title: m['title'],
      minutes: m['minutes'],
      tag: m['tag'],
      completedAt: DateTime.parse(m['completedAt']),
    );
  }
}

enum Mood { great, good, okay, low, awful }

class MoodEntry {
  final Mood mood;
  final DateTime at;
  final String? note;
  MoodEntry(this.mood, this.at, {this.note});

  Map<String, dynamic> toJson() => {
    'mood': mood.index,
    'at': at.toIso8601String(),
    'note': note,
  };

  factory MoodEntry.fromJson(Map<String, dynamic> m) =>
      MoodEntry(Mood.values[m['mood']], DateTime.parse(m['at']),
          note: m['note']);
}

String describeEnum(Object e) => e.toString().split('.').last;

/// ===============================
/// LOGIN SCREEN
/// ===============================
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final formKey = GlobalKey<FormState>();
  final emailCtrl = TextEditingController();
  final pwdCtrl = TextEditingController();
  bool obscure = true;
  bool loading = false;

  bool _isValidEmail(String v) =>
      RegExp(r'^[\w\.\-+]+@([\w\-]+\.)+[A-Za-z]{2,}$').hasMatch(v);

  Future<void> _submit() async {
    if (!formKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() => loading = true);
    await Future.delayed(const Duration(milliseconds: 800));
    setState(() => loading = false);
    Navigator.of(context)
        .pushReplacement(MaterialPageRoute(builder: (_) => const AppShell()));
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      body: Stack(
        children: [
          Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [cs.primary, cs.secondary],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
            ),
          ),
          Positioned(
              top: -120,
              left: -80,
              child: _WaveBubble(
                  color: Colors.white.withOpacity(0.15), size: 280)),
          Positioned(
              bottom: -140,
              right: -90,
              child: _WaveBubble(
                  color: Colors.white.withOpacity(0.12), size: 320)),
          SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding:
                const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
                child: Card(
                  elevation: 16,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(22)),
                  child: Padding(
                    padding: const EdgeInsets.all(20.0),
                    child: Form(
                      key: formKey,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const SizedBox(height: 6),
                          Icon(Icons.self_improvement,
                              color: cs.primary, size: 64),
                          const SizedBox(height: 8),
                          Text('Welcome back',
                              style: TextStyle(
                                  fontSize: 24,
                                  fontWeight: FontWeight.w800,
                                  color: cs.primary)),
                          const SizedBox(height: 18),
                          TextFormField(
                            controller: emailCtrl,
                            keyboardType: TextInputType.emailAddress,
                            decoration: const InputDecoration(
                              labelText: 'Email',
                              prefixIcon: Icon(Icons.email_outlined),
                            ),
                            validator: (v) {
                              if (v == null || v.trim().isEmpty) {
                                return 'Email is required';
                              }
                              if (!_isValidEmail(v.trim())) {
                                return 'Enter a valid email';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: 12),
                          TextFormField(
                            controller: pwdCtrl,
                            obscureText: obscure,
                            decoration: InputDecoration(
                              labelText: 'Password',
                              prefixIcon: const Icon(Icons.lock_outline),
                              suffixIcon: IconButton(
                                onPressed: () =>
                                    setState(() => obscure = !obscure),
                                icon: Icon(obscure
                                    ? Icons.visibility
                                    : Icons.visibility_off),
                              ),
                            ),
                            validator: (v) {
                              if (v == null || v.isEmpty) {
                                return 'Password is required';
                              }
                              if (v.length < 6) {
                                return 'Minimum 6 characters';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: 14),
                          SizedBox(
                            width: double.infinity,
                            child: ElevatedButton(
                              onPressed: loading ? null : _submit,
                              child: loading
                                  ? const SizedBox(
                                width: 22,
                                height: 22,
                                child: CircularProgressIndicator(
                                    strokeWidth: 2),
                              )
                                  : const Text('Log in'),
                            ),
                          ),
                          const SizedBox(height: 8),
                          TextButton(
                              onPressed: () {},
                              child: const Text('Forgot password?')),
                          const SizedBox(height: 6),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// ===============================
/// APP SHELL (Bottom Navigation)
/// ===============================
class AppShell extends StatefulWidget {
  const AppShell({super.key});
  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  late AppState state;
  int index = 0;

  @override
  void initState() {
    super.initState();
    state = AppState();
    state.load();
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      HomeTab(state: state),
      LibraryTab(state: state),
      ProgressTab(state: state),
      ProfileTab(state: state),
    ];
    return AnimatedBuilder(
      animation: state,
      builder: (_, __) => Scaffold(
        body: pages[index],
        bottomNavigationBar: NavigationBar(
          selectedIndex: index,
          onDestinationSelected: (i) => setState(() => index = i),
          destinations: const [
            NavigationDestination(icon: Icon(Icons.home_rounded), label: 'Home'),
            NavigationDestination(
                icon: Icon(Icons.library_music), label: 'Library'),
            NavigationDestination(
                icon: Icon(Icons.bar_chart_rounded), label: 'Progress'),
            NavigationDestination(
                icon: Icon(Icons.person_rounded), label: 'Profile'),
          ],
        ),
      ),
    );
  }
}

/// ===============================
/// HOME TAB (Goal + Mood + AI recs)
/// ===============================
class HomeTab extends StatelessWidget {
  final AppState state;
  const HomeTab({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    if (state.goal == null) {
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(18.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Choose your goal',
                  style:
                  TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
              const SizedBox(height: 12),
              const Text(
                  'We’ll personalize sessions based on what you need most.'),
              const SizedBox(height: 16),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  _GoalChip(
                      label: 'Stress',
                      icon: Icons.spa,
                      onTap: () => state.setGoal('Stress')),
                  _GoalChip(
                      label: 'Sleep',
                      icon: Icons.bedtime,
                      onTap: () => state.setGoal('Sleep')),
                  _GoalChip(
                      label: 'Focus',
                      icon: Icons.center_focus_strong,
                      onTap: () => state.setGoal('Focus')),
                ],
              ),
              const SizedBox(height: 24),
              Container(
                decoration: BoxDecoration(
                  color: cs.primaryContainer.withOpacity(0.35),
                  borderRadius: BorderRadius.circular(16),
                ),
                padding: const EdgeInsets.all(16),
                child: const Text(
                  'Tip: You can change your goal anytime from Profile > Preferences.',
                  style: TextStyle(fontSize: 14),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final lastMood =
    state.moodHistory.isNotEmpty ? state.moodHistory.first.mood : null;
    final recs = recommendationsByMoodAndTime(state.goal!, lastMood);

    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          Text('Good to see you 👋',
              style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: cs.primary)),
          const SizedBox(height: 6),
          Text('Goal: ${state.goal}',
              style:
              const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
          const SizedBox(height: 14),
          const _QuoteCard(),
          const SizedBox(height: 16),
          const Text('How are you feeling?',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _MoodChip(
                  label: 'Great',
                  mood: Mood.great,
                  color: Colors.green),
              _MoodChip(
                  label: 'Good',
                  mood: Mood.good,
                  color: Colors.lightGreen),
              _MoodChip(
                  label: 'Okay',
                  mood: Mood.okay,
                  color: Colors.amber),
              _MoodChip(label: 'Low', mood: Mood.low, color: Colors.orange),
              _MoodChip(
                  label: 'Awful',
                  mood: Mood.awful,
                  color: Colors.redAccent),
            ].map((w) => _MoodAction(state: state, child: w)).toList(),
          ),
          const SizedBox(height: 18),
          const Text('Recommended for you',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          const SizedBox(height: 10),
          for (final s in recs) _SessionTile(session: s, state: state),
          const SizedBox(height: 20),
          const Text('Quick breathing',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          _BreathingCard(onStart: (ctx) {
            Navigator.push(
              ctx,
              MaterialPageRoute(
                builder: (_) => SessionPlayer(
                  state: state,
                  session: Session(
                    id: 'breath-1',
                    title: 'Box Breathing (4-4-4-4)',
                    minutes: 3,
                    tag: 'Breathing',
                  ),
                ),
              ),
            );
          }),
        ],
      ),
    );
  }
}

class _GoalChip extends StatelessWidget {
  final String label;
  final IconData icon;
  final VoidCallback onTap;
  const _GoalChip(
      {required this.label, required this.icon, required this.onTap});
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(28),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: cs.primaryContainer.withOpacity(0.6),
          borderRadius: BorderRadius.circular(28),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 18),
          const SizedBox(width: 8),
          Text(label,
              style: const TextStyle(fontWeight: FontWeight.w700)),
        ]),
      ),
    );
  }
}

class _MoodAction extends StatelessWidget {
  final AppState state;
  final Widget child;
  const _MoodAction({required this.state, required this.child});
  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(22),
      onTap: () {
        if (child is _MoodChip) {
          final m = (child as _MoodChip).mood;
          state.logMood(m);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Logged mood: ${describeEnum(m)}')),
          );
        }
      },
      child: child,
    );
  }
}

class _MoodChip extends StatelessWidget {
  final String label;
  final Mood mood;
  final Color color;
  const _MoodChip(
      {required this.label, required this.mood, required this.color});
  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: color.withOpacity(0.18),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: color.withOpacity(0.5)),
      ),
      child: Text(label,
          style:
          TextStyle(fontWeight: FontWeight.w700, color: color)),
    );
  }
}

class _QuoteCard extends StatelessWidget {
  const _QuoteCard();
  @override
  Widget build(BuildContext context) {
    final quotes = [
      'You are exactly where you need to be.',
      'Small steps every day lead to big changes.',
      'Breathe in calm, breathe out stress.',
      'Consistency beats intensity.',
    ]..shuffle();
    final q = quotes.first;
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cs.secondaryContainer.withOpacity(0.5),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Icon(Icons.format_quote_rounded,
              color: cs.secondary, size: 30),
          const SizedBox(width: 10),
          Expanded(
              child: Text(q,
                  style: const TextStyle(fontSize: 15.5))),
        ],
      ),
    );
  }
}

class _BreathingCard extends StatelessWidget {
  final void Function(BuildContext context) onStart;
  const _BreathingCard({required this.onStart});
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Card(
      shape:
      RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: cs.secondaryContainer,
          child: const Icon(Icons.air),
        ),
        title: const Text('Start 3-min Box Breathing'),
        subtitle:
        const Text('4s inhale • 4s hold • 4s exhale • 4s hold'),
        trailing: const Icon(Icons.play_arrow_rounded),
        onTap: () => onStart(context),
      ),
    );
  }
}

/// ===============================
/// LIBRARY TAB (All sessions)
/// ===============================
class LibraryTab extends StatelessWidget {
  final AppState state;
  const LibraryTab({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          const Text('All Sessions',
              style:
              TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
          const SizedBox(height: 10),
          for (final s in _allSessions)
            _SessionTile(session: s, state: state),
        ],
      ),
    );
  }
}

class Session {
  final String id;
  final String title;
  final int minutes;
  final String tag; // Stress | Sleep | Focus | Breathing
  Session(
      {required this.id,
        required this.title,
        required this.minutes,
        required this.tag});
}

final _allSessions = <Session>[
  Session(id: 's1', title: 'Calm the Mind', minutes: 5, tag: 'Stress'),
  Session(id: 's2', title: 'Evening Wind Down', minutes: 10, tag: 'Sleep'),
  Session(id: 's3', title: 'Laser Focus', minutes: 8, tag: 'Focus'),
  Session(id: 's4', title: 'Body Scan', minutes: 12, tag: 'Stress'),
  Session(id: 's5', title: 'Deep Sleep Prep', minutes: 15, tag: 'Sleep'),
  Session(id: 's6', title: 'Study Booster', minutes: 6, tag: 'Focus'),
];

List<Session> recommendationsByMoodAndTime(String goal, Mood? lastMood) {
  final now = TimeOfDay.now();
  final evening = now.hour >= 20 || now.hour <= 6;

  if (lastMood == Mood.low || lastMood == Mood.awful) {
    return _allSessions
        .where((s) => s.tag == 'Stress' && s.minutes <= 8)
        .take(3)
        .toList();
  }
  if (evening && goal == 'Sleep') {
    return _allSessions.where((s) => s.tag == 'Sleep').take(3).toList();
  }
  final goalList = _allSessions.where((s) => s.tag == goal).toList();
  return goalList.isNotEmpty
      ? goalList
      : _allSessions.take(3).toList();
}

class _SessionTile extends StatelessWidget {
  final Session session;
  final AppState state;
  const _SessionTile({required this.session, required this.state});
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: cs.primaryContainer,
          child: Text('${session.minutes}m',
              style: const TextStyle(fontSize: 12)),
        ),
        title: Text(session.title,
            style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(session.tag),
        trailing: const Icon(Icons.play_arrow_rounded),
        onTap: () {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) =>
                  SessionPlayer(state: state, session: session),
            ),
          );
        },
      ),
    );
  }
}

/// ===============================
/// SESSION PLAYER (Timer)
/// ===============================
class SessionPlayer extends StatefulWidget {
  final AppState state;
  final Session session;
  const SessionPlayer(
      {super.key, required this.state, required this.session});
  @override
  State<SessionPlayer> createState() => _SessionPlayerState();
}

class _SessionPlayerState extends State<SessionPlayer> {
  Timer? _timer;
  int _remaining = 0;
  bool _running = false;

  @override
  void initState() {
    super.initState();
    _remaining = widget.session.minutes * 60;
  }

  void _toggle() {
    if (_running) {
      _timer?.cancel();
      setState(() => _running = false);
      return;
    }
    setState(() => _running = true);
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (_remaining <= 1) {
        t.cancel();
        setState(() {
          _running = false;
          _remaining = 0;
        });
        _complete();
      } else {
        setState(() => _remaining--);
      }
    });
  }

  Future<void> _complete() async {
    await widget.state.completeSession(
      widget.session.id,
      widget.session.title,
      widget.session.minutes,
      widget.session.tag,
    );
    if (!mounted) return;
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Great job!'),
        content: Text(
            'You completed "${widget.session.title}" (${widget.session.minutes} min).'),
        actions: [
          TextButton(
            onPressed: () =>
                Navigator.popUntil(context, (r) => r.isFirst),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  String _fmt(int s) {
    final m = s ~/ 60;
    final ss = s % 60;
    return '${m.toString().padLeft(2, '0')}:${ss.toString().padLeft(2, '0')}';
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(widget.session.title)),
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text('${widget.session.minutes} min • ${widget.session.tag}',
                style: const TextStyle(fontSize: 14)),
            const SizedBox(height: 10),
            Container(
              width: 220,
              height: 220,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: cs.primaryContainer.withOpacity(0.5),
              ),
              child: Center(
                child: Text(
                  _fmt(_remaining),
                  style: const TextStyle(
                      fontSize: 42, fontWeight: FontWeight.w800),
                ),
              ),
            ),
            const SizedBox(height: 22),
            ElevatedButton.icon(
              onPressed: _toggle,
              icon:
              Icon(_running ? Icons.pause : Icons.play_arrow),
              label: Text(_running ? 'Pause' : 'Start'),
            ),
          ],
        ),
      ),
    );
  }
}

/// ===============================
/// PROGRESS TAB (KPI + History)
/// ===============================
class ProgressTab extends StatelessWidget {
  final AppState state;
  const ProgressTab({super.key, required this.state});
  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          const Text('Your Progress',
              style:
              TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                  child: _Kpi(
                      title: 'Minutes',
                      value: '${state.totalMinutes}')),
              const SizedBox(width: 10),
              Expanded(
                  child: _Kpi(
                      title: 'Sessions',
                      value: '${state.sessionCount}')),
              const SizedBox(width: 10),
              Expanded(
                  child:
                  _Kpi(title: 'Streak', value: '${state.currentStreak}')),
            ],
          ),
          const SizedBox(height: 18),
          const Text('Recent sessions',
              style:
              TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          if (state.recent.isEmpty)
            const Text(
                'No sessions yet. Start one from Home or Library.'),
          for (final r in state.recent)
            ListTile(
              leading: const Icon(Icons.check_circle,
                  color: Colors.green),
              title: Text('${r.title} • ${r.minutes}m',
                  style:
                  const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text(
                  '${r.tag} • ${r.completedAt.toLocal().toString().substring(0, 16)}'),
            ),
          const SizedBox(height: 16),
          const Text('Mood history',
              style:
              TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          if (state.moodHistory.isEmpty)
            const Text('No mood check-ins yet.'),
          for (final m in state.moodHistory.take(10))
            ListTile(
              leading: Icon(Icons.emoji_emotions, color: {
                Mood.great: Colors.green,
                Mood.good: Colors.lightGreen,
                Mood.okay: Colors.amber,
                Mood.low: Colors.orange,
                Mood.awful: Colors.redAccent,
              }[m.mood]),
              title: Text('Mood: ${describeEnum(m.mood)}'),
              subtitle: Text(
                  m.at.toLocal().toString().substring(0, 16)),
            ),
        ],
      ),
    );
  }
}

class _Kpi extends StatelessWidget {
  final String title;
  final String value;
  const _Kpi({required this.title, required this.value});
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding:
      const EdgeInsets.symmetric(horizontal: 14, vertical: 18),
      decoration: BoxDecoration(
        color: cs.primaryContainer.withOpacity(0.6),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          Text(value,
              style: const TextStyle(
                  fontSize: 22, fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          Text(title),
        ],
      ),
    );
  }
}

/// ===============================
/// PROFILE TAB (Reminders + Prefs)
/// ===============================
class ProfileTab extends StatelessWidget {
  final AppState state;
  const ProfileTab({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 26,
                backgroundColor: cs.primaryContainer,
                child: const Icon(Icons.person),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Text('You',
                    style: TextStyle(
                        fontSize: 22, fontWeight: FontWeight.w800)),
              ),
            ],
          ),
          const SizedBox(height: 16),
          const Text('Preferences',
              style: TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          ListTile(
            title: const Text('Goal'),
            subtitle: Text(state.goal ?? 'Not set'),
            trailing: const Icon(Icons.edit),
            onTap: () => _changeGoal(context, state),
          ),
          const Divider(),
          const Text('Reminders',
              style: TextStyle(fontWeight: FontWeight.w700)),
          ListTile(
            leading: const Icon(Icons.notifications_active),
            title: Text(state.reminderTime == null
                ? 'No daily reminder'
                : 'Daily reminder at ${state.reminderTime!.format(context)}'),
            trailing: const Icon(Icons.edit),
            onTap: () async {
              final now = TimeOfDay.now();
              final picked = await showTimePicker(
                context: context,
                initialTime: state.reminderTime ?? now,
              );
              if (picked != null) {
                await state.setReminder(picked);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                        content: Text(
                            'Daily reminder set: ${picked.format(context)}')),
                  );
                }
              }
            },
          ),
          ListTile(
            leading: const Icon(Icons.notifications_off),
            title: const Text('Turn off reminder'),
            onTap: () async {
              await state.setReminder(null);
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                      content: Text('Daily reminder turned off')),
                );
              }
            },
          ),
          const Divider(),
          const Text('Privacy',
              style: TextStyle(fontWeight: FontWeight.w700)),
          SwitchListTile(
            value: true,
            onChanged: (_) {},
            title: const Text('Keep session history on device'),
            subtitle: const Text(
                'Your progress is stored locally via secure storage.'),
          ),
          ListTile(
            leading:
            const Icon(Icons.delete_forever, color: Colors.red),
            title: const Text('Clear all data'),
            onTap: () async {
              final ok = await showDialog<bool>(
                context: context,
                builder: (_) => AlertDialog(
                  title: const Text('Clear all data?'),
                  content: const Text(
                      'This will reset progress and preferences.'),
                  actions: [
                    TextButton(
                        onPressed: () =>
                            Navigator.pop(context, false),
                        child: const Text('Cancel')),
                    TextButton(
                        onPressed: () =>
                            Navigator.pop(context, true),
                        child: const Text('Clear')),
                  ],
                ),
              );
              if (ok == true) await state.clearAll();
            },
          ),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.logout),
            title: const Text('Log out'),
            onTap: () => Navigator.of(context).pushAndRemoveUntil(
              MaterialPageRoute(builder: (_) => const LoginScreen()),
                  (_) => false,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _changeGoal(BuildContext context, AppState state) async {
    final g = await showModalBottomSheet<String>(
      context: context,
      builder: (_) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const ListTile(
                title: Text('Choose goal',
                    style:
                    TextStyle(fontWeight: FontWeight.w800))),
            ListTile(
                leading: const Icon(Icons.spa),
                title: const Text('Stress'),
                onTap: () => Navigator.pop(context, 'Stress')),
            ListTile(
                leading: const Icon(Icons.bedtime),
                title: const Text('Sleep'),
                onTap: () => Navigator.pop(context, 'Sleep')),
            ListTile(
                leading: const Icon(Icons.center_focus_strong),
                title: const Text('Focus'),
                onTap: () => Navigator.pop(context, 'Focus')),
            const SizedBox(height: 6),
          ],
        ),
      ),
    );
    if (g != null) await state.setGoal(g);
  }
}

/// ===============================
/// DECORATIVE WAVE BUBBLE
/// ===============================
class _WaveBubble extends StatelessWidget {
  final Color color;
  final double size;
  const _WaveBubble({required this.color, required this.size});
  @override
  Widget build(BuildContext context) {
    return Transform.rotate(
      angle: 0.3,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(size),
        ),
      ),
    );
  }
}