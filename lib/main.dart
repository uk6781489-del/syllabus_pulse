import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'data/database.dart';
import 'providers/study_provider.dart';
import 'screens/main_shell.dart';
import 'services/notification_service.dart';

const String _kThemeModeKey = 'syllabus_pulse.theme_mode';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final database = AppDatabase();
  final notificationService = NotificationService();
  await notificationService.init();

  final studyProvider = StudyProvider(
    db: database,
    notificationService: notificationService,
  );
  await studyProvider.initialize();

  final prefs = SharedPreferencesAsync();
  final savedTheme = await prefs.getString(_kThemeModeKey);
  final initialThemeMode = switch (savedTheme) {
    'light' => ThemeMode.light,
    'dark' => ThemeMode.dark,
    _ => ThemeMode.system,
  };

  runApp(
    ChangeNotifierProvider<StudyProvider>.value(
      value: studyProvider,
      child: SyllabusPulseApp(initialThemeMode: initialThemeMode),
    ),
  );
}

class ThemeController extends InheritedWidget {
  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onThemeModeChanged;

  const ThemeController({
    super.key,
    required this.themeMode,
    required this.onThemeModeChanged,
    required super.child,
  });

  static ThemeController of(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<ThemeController>()!;
  }

  @override
  bool updateShouldNotify(ThemeController oldWidget) {
    return oldWidget.themeMode != themeMode;
  }
}

class SyllabusPulseApp extends StatefulWidget {
  final ThemeMode initialThemeMode;

  const SyllabusPulseApp({
    super.key,
    required this.initialThemeMode,
  });

  @override
  State<SyllabusPulseApp> createState() => _SyllabusPulseAppState();
}

class _SyllabusPulseAppState extends State<SyllabusPulseApp>
    with WidgetsBindingObserver {
  late ThemeMode _themeMode;
  final SharedPreferencesAsync _prefs = SharedPreferencesAsync();

  @override
  void initState() {
    super.initState();
    _themeMode = widget.initialThemeMode;
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      context.read<StudyProvider>().reconcileStreakOnForeground();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _setThemeMode(ThemeMode mode) async {
    setState(() => _themeMode = mode);
    final raw = switch (mode) {
      ThemeMode.light => 'light',
      ThemeMode.dark => 'dark',
      ThemeMode.system => 'system',
    };
    await _prefs.setString(_kThemeModeKey, raw);
  }

  @override
  Widget build(BuildContext context) {
    const seedColor = Color(0xFF3B6EF6);

    final lightScheme = ColorScheme.fromSeed(
      seedColor: seedColor,
      brightness: Brightness.light,
    );
    final darkScheme = ColorScheme.fromSeed(
      seedColor: seedColor,
      brightness: Brightness.dark,
    );

    return ThemeController(
      themeMode: _themeMode,
      onThemeModeChanged: _setThemeMode,
      child: MaterialApp(
        title: 'SyllabusPulse',
        debugShowCheckedModeBanner: false,
        themeMode: _themeMode,
        theme: ThemeData(
          useMaterial3: true,
          colorScheme: lightScheme,
          cardTheme: CardThemeData(
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: lightScheme.outlineVariant),
            ),
          ),
        ),
        darkTheme: ThemeData(
          useMaterial3: true,
          colorScheme: darkScheme,
          cardTheme: CardThemeData(
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: darkScheme.outlineVariant),
            ),
          ),
        ),
        home: const MainShell(),
      ),
    );
  }
}
