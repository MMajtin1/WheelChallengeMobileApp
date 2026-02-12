import 'dart:math';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:intl/intl.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:permission_handler/permission_handler.dart';

// Background notification action handler for Android
@pragma('vm:entry-point')
Future<void> notificationTapBackground(NotificationResponse response) async {
  final prefs = await SharedPreferences.getInstance();
  final payload = response.payload ?? DateFormat('yyyy-MM-dd').format(DateTime.now());
  final actionId = response.actionId;
  if (actionId != null) {
    final a = actionId.toUpperCase();
    if (a == 'YES' || a == 'YES_ACTION') {
      await prefs.setBool('done_$payload', true);
    } else if (a == 'NO' || a == 'NO_ACTION') {
      await prefs.setBool('done_$payload', false);
    }
  }
}

void main() {
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF1E1E2C),
        bottomNavigationBarTheme: const BottomNavigationBarThemeData(
          backgroundColor: Color(0xFF2F2F3E),
          selectedItemColor: Colors.purpleAccent,
          unselectedItemColor: Colors.grey,
        ),
      ),
      home: const Home(),
    );
  }
}

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  int _index = 0;
  final pages = const [WheelPage(), CalendarPage()];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: pages[_index],
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _index,
        onTap: (i) => setState(() => _index = i),
        items: const [
          BottomNavigationBarItem(icon: Icon(Icons.casino), label: "Main"),
          BottomNavigationBarItem(icon: Icon(Icons.calendar_month), label: "Calendar"),
        ],
      ),
    );
  }
}

class WheelPage extends StatefulWidget {
  const WheelPage({super.key});
  @override
  State<WheelPage> createState() => _WheelPageState();
}

class _WheelPageState extends State<WheelPage>
    with SingleTickerProviderStateMixin {
  final options = [
    "500 push ups",
    "150 pull ups",
    "30 minute plank",
    "30 minutes stretching",
  ];

  final colors = [
    Colors.redAccent,
    Colors.greenAccent,
    Colors.blueAccent,
    Colors.orangeAccent,
  ];

  String result = "Spin the wheel";
  bool spinning = false;
  double angle = 0.0;

  late AnimationController controller;
  late Animation<double> animation;

  final FlutterLocalNotificationsPlugin _notifications = FlutterLocalNotificationsPlugin();

  @override
  void initState() {
    super.initState();

    controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 3),
    );

    animation = AlwaysStoppedAnimation(angle);

    controller.addListener(() {
      setState(() {});
    });

    controller.addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        if (!mounted) return;
        setState(() {
          spinning = false;
        });
        _showTaskNotification();
      }
    });

    // Load any saved result for today so the UI persists across restarts
    _loadSavedResult();
    _initNotifications();
  }

  Future<void> _loadSavedResult() async {
    final prefs = await SharedPreferences.getInstance();
    final today = DateFormat('yyyy-MM-dd').format(DateTime.now());
    final saved = prefs.getString('result_$today');
    if (!mounted) return;
    if (saved != null && saved.isNotEmpty) {
      setState(() {
        result = saved;
        spinning = false;
      });
    }
  }

  Future<void> _initNotifications() async {
    const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
    final darwinInit = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );

    final settings = InitializationSettings(android: androidInit, iOS: darwinInit);

    await _notifications.initialize(
      settings: settings,
      onDidReceiveNotificationResponse: (response) {
        _handleNotificationResponse(response);
      },
      onDidReceiveBackgroundNotificationResponse: notificationTapBackground,
    );

    // Request notification permission on each app open until granted
    await _repeatNotificationPermissionUntilGranted();
  }

  Future<void> _repeatNotificationPermissionUntilGranted() async {
    while (true) {
      final status = await Permission.notification.status;
      if (status.isGranted) break;
      await Permission.notification.request();
      // Give the user a moment to respond, then check again
      await Future.delayed(const Duration(milliseconds: 500));
    }
  }

  Future<void> _requestNotificationPermissionIfNeeded() async {
    final status = await Permission.notification.status;
    if (!status.isGranted) {
      await Permission.notification.request();
    }
  }

  void _handleNotificationResponse(NotificationResponse response) async {
    final prefs = await SharedPreferences.getInstance();
    final payload = response.payload ?? DateFormat('yyyy-MM-dd').format(DateTime.now());

    // If an action id is provided handle yes/no; otherwise if the user tapped the
    // notification body, open the in-app dialog to confirm.
    final actionId = response.actionId;
    if (actionId != null) {
      final a = actionId.toUpperCase();
      if (a == 'YES' || a == 'YES_ACTION') {
        await prefs.setBool('done_$payload', true);
        await _notifications.cancel(id: 0);
        if (!mounted) return;
        setState(() {});
      } else if (a == 'NO' || a == 'NO_ACTION') {
        await prefs.setBool('done_$payload', false);
        await _notifications.cancel(id: 0);
        if (!mounted) return;
        setState(() {});
      }
    } else {
      // tapped notification body — show the dialog in-app
      if (!mounted) return;
      await showTaskDialog();
    }
  }

  Future<void> _showTaskNotification() async {
    final today = DateFormat('yyyy-MM-dd').format(DateTime.now());

    // If there's no result, do nothing
    if (result == 'Spin the wheel' || result.isEmpty) return;

    final status = await Permission.notification.status;
    if (!status.isGranted) {
      // Fallback: show in-app dialog if permission not granted
      await _requestNotificationPermissionIfNeeded();
      if (!mounted) return;
      await showTaskDialog();
      return;
    }

    // Build notification details with action buttons.
    final androidDetails = AndroidNotificationDetails(
      'daily_wheel_channel',
      'Daily Wheel',
      channelDescription: 'Daily wheel reminders',
      importance: Importance.max,
      priority: Priority.high,
      ongoing: true,
      autoCancel: false,
      actions: <AndroidNotificationAction>[
        const AndroidNotificationAction('yes_action', 'YES'),
        const AndroidNotificationAction('no_action', 'NO'),
      ],
    );

    final iosDetails = DarwinNotificationDetails(
      categoryIdentifier: 'daily_wheel',
      presentAlert: true,
      presentBadge: false,
      presentSound: false,
    );

    await _notifications.show(
      id: 0,
      title: "Today's task done?",
      body: result,
      notificationDetails: NotificationDetails(android: androidDetails, iOS: iosDetails),
      payload: today,
    );
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  Future<void> spin() async {
    if (spinning) return;

    final prefs = await SharedPreferences.getInstance();
    final today = DateFormat('yyyy-MM-dd').format(DateTime.now());

    final alreadySpun = prefs.getBool('spun_$today') ?? false;
    if (alreadySpun) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text("Sorry but you are not sigma enough to spin more than once a day!"),
        ),
      );
      return;
    }

    spinning = true;

    final choice = Random().nextInt(options.length);
    final spins = 4 + Random().nextDouble();
    final sweep = 2 * pi / options.length;

    // Compute targetAngle so the chosen segment's center lands at the top pointer (-pi/2).
    final pointerAngle = -pi / 2;
    final centerOfChoice = (choice + 0.5) * sweep;
    final offsetToPointer = pointerAngle - centerOfChoice;

    final targetAngle = spins * 2 * pi + offsetToPointer;

    animation = Tween<double>(
      begin: angle,
      end: angle + targetAngle,
    ).animate(
      CurvedAnimation(parent: controller, curve: Curves.easeOutCubic),
    );

    controller.forward(from: 0).whenComplete(() async {
      // Update angle and result within setState so the UI reflects the change
      if (!mounted) return;
      setState(() {
        angle += targetAngle;
      });

      // Normalize final angle to [0, 2pi)
      final twoPi = 2 * pi;
      double normalized = angle % twoPi;
      if (normalized < 0) normalized += twoPi;

      // Determine which segment is at the top pointer
      double raw = (pointerAngle - normalized) % twoPi;
      if (raw < 0) raw += twoPi;
      final selected = (raw / sweep).floor() % options.length;

      if (!mounted) return;
      setState(() {
        result = options[selected];
      });

      // persist the selected result for today so it remains visible
      await prefs.setString('result_$today', result);
      await prefs.setBool('spun_$today', true);
    });
  }

  Future<void> showTaskDialog() async {
    final prefs = await SharedPreferences.getInstance();
    final today = DateFormat('yyyy-MM-dd').format(DateTime.now());

    if (!mounted) return;

    final done = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: const Color(0xFF2F2F3E),
        title: const Text(
          "Today's task done?",
          style: TextStyle(color: Colors.white),
        ),
        content: Text(
          result,
          style: const TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text("YES", style: TextStyle(color: Colors.greenAccent)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text("NO", style: TextStyle(color: Colors.redAccent)),
          ),
        ],
      ),
    );

    if (done != null) {
      await prefs.setBool('done_$today', done);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          SizedBox(
            width: 250,
            height: 250,
            child: Stack(
              alignment: Alignment.center,
              children: [
                SizedBox(
                  width: 250,
                  height: 250,
                  child: Transform.rotate(
                    angle: animation.value,
                    child: Directionality(
                      textDirection: ui.TextDirection.ltr,
                      child: CustomPaint(
                        painter: WheelPainter(options, colors),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: 6,
                  child: SizedBox(
                    width: 28,
                    height: 28,
                    child: CustomPaint(
                      painter: PointerPainter(color: Colors.white),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 30),
          Text(
            result,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.bold,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 20),
          GestureDetector(
            onTap: spinning ? null : spin,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 50, vertical: 18),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Colors.purpleAccent, Colors.blueAccent],
                ),
                borderRadius: BorderRadius.circular(30),
              ),
              child: const Text(
                "SPIN",
                style: TextStyle(
                  fontSize: 20,
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),

          // Read-only box showing today's challenge after spinning
          if (result != "Spin the wheel")
            Container(
              width: 280,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: Colors.grey.shade900,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.white12),
              ),
              child: RichText(
                textAlign: TextAlign.center,
                text: TextSpan(
                  children: [
                    const TextSpan(
                      text: "Today's challenge is:\n",
                      style: TextStyle(color: Colors.white70, fontSize: 14),
                    ),
                    TextSpan(
                      text: result,
                      style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class WheelPainter extends CustomPainter {
  final List<String> options;
  final List<Color> colors;

  WheelPainter(this.options, this.colors);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..style = PaintingStyle.fill;
    final radius = size.width / 2;
    final center = Offset(radius, radius);
    final sweep = 2 * pi / options.length;

    for (int i = 0; i < options.length; i++) {
      paint.color = colors[i];
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        i * sweep,
        sweep,
        true,
        paint,
      );
    }

    final textPainter = TextPainter(
      textAlign: TextAlign.center,
      textDirection: ui.TextDirection.ltr,
    );

    for (int i = 0; i < options.length; i++) {
      final angle = (i + 0.5) * sweep;
      final offset = Offset(
        center.dx + radius * 0.6 * cos(angle) - 30,
        center.dy + radius * 0.6 * sin(angle) - 10,
      );

      textPainter.text = TextSpan(
        text: options[i],
        style: const TextStyle(
          color: Colors.white,
          fontSize: 12,
          fontWeight: FontWeight.bold,
        ),
      );

      textPainter.layout(maxWidth: 100);
      textPainter.paint(canvas, offset);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}

class PointerPainter extends CustomPainter {
  final Color color;
  PointerPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color..style = PaintingStyle.fill;
    final path = Path();
    final w = size.width;
    final h = size.height;
    path.moveTo(w / 2, 0);
    path.lineTo(w * 0.9, h);
    path.lineTo(w * 0.1, h);
    path.close();
    canvas.drawPath(path, paint);

    final border = Paint()
      ..color = const Color.fromRGBO(0, 0, 0, 0.25)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    canvas.drawPath(path, border);
  }

  @override
  bool shouldRepaint(covariant PointerPainter old) => old.color != color;
}

class CalendarPage extends StatefulWidget {
  const CalendarPage({super.key});
  @override
  State<CalendarPage> createState() => _CalendarPageState();
}

class _CalendarPageState extends State<CalendarPage> {
  Map<String, bool> data = {};

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;

    setState(() {
      data = {
        for (final key in prefs.getKeys())
          if (key.startsWith('done_'))
            key.replaceFirst('done_', ''): prefs.getBool(key) ?? false
      };
    });
  }

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> _setTodayDone(bool done) async {
    final prefs = await SharedPreferences.getInstance();
    final todayKey = DateFormat('yyyy-MM-dd').format(DateTime.now());
    await prefs.setBool('done_$todayKey', done);
    await load();
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final year = now.year;
    final month = now.month;

    final startOfMonth = DateTime(year, month, 1);
    final daysInMonth = DateTime(year, month + 1, 0).day;

    // weekday in Dart: Mon=1..Sun=7. We want Sunday first column (0)
    final offset = startOfMonth.weekday % 7;
    final totalCells = ((offset + daysInMonth) / 7).ceil() * 7;

    final daysInYear = DateTime(year, 12, 31).difference(DateTime(year, 1, 1)).inDays + 1;

    // compute progress
    int monthDone = 0;
    for (int d = 1; d <= daysInMonth; d++) {
      final key = DateFormat('yyyy-MM-dd').format(DateTime(year, month, d));
      if (data[key] == true) monthDone++;
    }
    int yearDone = data.keys.length;

    final monthProgress = daysInMonth > 0 ? monthDone / daysInMonth : 0.0;
    final yearProgress = daysInYear > 0 ? yearDone / daysInYear : 0.0;

    final nextMonthDate = DateTime(year, month + 1, 1);

    return Padding(
      padding: const EdgeInsets.all(12.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      DateFormat.yMMMM().format(now),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Month progress: ${ (monthProgress*100).toStringAsFixed(0)}% ', style: const TextStyle(color: Colors.white70)),
                              const SizedBox(height: 6),
                              LinearProgressIndicator(value: monthProgress, color: Colors.greenAccent, backgroundColor: Colors.grey.shade800),
                              const SizedBox(height: 8),
                              Text('Year progress: ${ (yearProgress*100).toStringAsFixed(0)}% ', style: const TextStyle(color: Colors.white70)),
                              const SizedBox(height: 6),
                              LinearProgressIndicator(value: yearProgress, color: Colors.purpleAccent, backgroundColor: Colors.grey.shade800),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        // Today's task toggle button
                        Column(
                          children: [
                            ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.blueGrey,
                              ),
                              onPressed: () async {
                                final key = DateFormat('yyyy-MM-dd').format(now);
                                final wasDone = data[key] == true;
                                final messenger = ScaffoldMessenger.of(context);
                                await _setTodayDone(!wasDone);
                                if (!mounted) return;
                                messenger.showSnackBar(
                                  SnackBar(content: Text(!wasDone ? 'Marked today done' : 'Marked today not done')),
                                );
                              },
                              child: const Text("Today's task"),
                            ),
                            const SizedBox(height: 8),
                            Builder(builder: (_) {
                              final key = DateFormat('yyyy-MM-dd').format(now);
                              final done = data[key] == true;
                              return Text(done ? 'Done' : 'Not done', style: TextStyle(color: done ? Colors.greenAccent : Colors.redAccent));
                            }),
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              // Next month preview
              Container(
                width: 120,
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.grey.shade900,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      DateFormat.MMM().format(nextMonthDate),
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 6),
                    SizedBox(
                      height: 80,
                      child: _buildMiniMonth(nextMonthDate.year, nextMonthDate.month),
                    ),
                  ],
                ),
              ),
            ],
          ),

          const SizedBox(height: 12),

          // Weekday headers
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6.0),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: ['S','M','T','W','T','F','S'].map((d) => Expanded(child: Center(child: Text(d, style: const TextStyle(color: Colors.white70))))).toList(),
            ),
          ),

          // Month grid
          Expanded(
            child: GridView.builder(
              padding: const EdgeInsets.only(top: 8),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 7,
                crossAxisSpacing: 6,
                mainAxisSpacing: 6,
              ),
              itemCount: totalCells,
              itemBuilder: (_, idx) {
                final dayNum = idx - offset + 1;
                if (dayNum < 1 || dayNum > daysInMonth) {
                  return Container();
                }

                final date = DateTime(year, month, dayNum);
                final key = DateFormat('yyyy-MM-dd').format(date);
                final done = data[key] == true;

                Color boxColor = done ? Colors.greenAccent : Colors.grey.shade700;
                final isToday = date.year == now.year && date.month == now.month && date.day == now.day;
                if (isToday) {
                  boxColor = done ? Colors.greenAccent : Colors.redAccent;
                }

                return Container(
                  alignment: Alignment.topLeft,
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: boxColor,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text('$dayNum', style: const TextStyle(color: Colors.white, fontSize: 12)),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMiniMonth(int year, int month) {
    final start = DateTime(year, month, 1);
    final offset = start.weekday % 7;
    final days = DateTime(year, month + 1, 0).day;
    final total = ((offset + days) / 7).ceil() * 7;

    return GridView.builder(
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 7,
        mainAxisSpacing: 2,
        crossAxisSpacing: 2,
      ),
      itemCount: total,
      itemBuilder: (_, i) {
        final d = i - offset + 1;
        if (d < 1 || d > days) return const SizedBox.shrink();
        return Center(child: Text('$d', style: const TextStyle(color: Colors.white70, fontSize: 10)));
      },
    );
  }
}
