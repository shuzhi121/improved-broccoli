import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'core/database/database_helper.dart';
import 'core/services/dictionary_seeder.dart';
import 'features/reader/reader_page.dart';
import 'features/settings/agreement_page.dart';
import 'features/vocabulary_book/vocabulary_page.dart';
import 'features/review/review_page.dart';
import 'features/ai_chat/ai_chat_page.dart';
import 'features/vocabulary_book/vocabulary_page.dart' show VocabularyPageState;

/// 统一入口
void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // ---- 平台检测：仅在桌面环境使用 sqflite_ffi ----
  bool isDesktop = false;
  try {
    isDesktop = Platform.isWindows || Platform.isMacOS || Platform.isLinux;
  } catch (_) {}
  if (isDesktop) {
    try {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
    } catch (e) {
      debugPrint('桌面 FFI 初始化失败: $e');
    }
  }

  // 加载环境变量
  try {
    await dotenv.load(fileName: '.env');
  } catch (_) {}

  // 初始化数据库
  try {
    await DatabaseHelper.instance.database;
  } catch (e) {
    debugPrint('数据库初始化失败: $e');
  }

  runApp(const EnglishTranslatorApp());
}

class EnglishTranslatorApp extends StatelessWidget {
  const EnglishTranslatorApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '英语阅读翻译器',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF1565C0),
          brightness: Brightness.light,
        ),
        useMaterial3: true,
        appBarTheme: const AppBarTheme(
          centerTitle: true,
          elevation: 0,
        ),
      ),
      home: const _SplashScreen(),
    );
  }
}

/// 启动画面：词库植入 + 合规协议同意
class _SplashScreen extends StatefulWidget {
  const _SplashScreen();

  @override
  State<_SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<_SplashScreen> {
  String _status = '正在准备...';
  bool _done = false;
  bool _error = false;
  bool? _needsAgreement; // null=检查中, true=需要同意, false=已同意过

  static const String _agreedKey = 'user_agreement_accepted';

  @override
  void initState() {
    super.initState();
    _doSeed();
  }

  Future<void> _doSeed() async {
    try {
      setState(() => _status = '正在加载离线词库（35 万词汇）...');

      final seeder = DictionarySeeder();
      final copied = await seeder.copyIfNeeded();

      if (mounted) {
        setState(() {
          _status = copied ? '离线词库加载完成' : '词库已就绪';
        });
        await Future.delayed(const Duration(milliseconds: 400));

        // 检查用户是否已同意协议
        final prefs = await SharedPreferences.getInstance();
        final agreed = prefs.getBool(_agreedKey) ?? false;

        if (mounted) {
          setState(() {
            _needsAgreement = !agreed;
            _done = true;
          });
        }
      }
    } catch (e) {
      debugPrint('词库复制失败: $e');
      if (mounted) {
        setState(() {
          _status = '词库加载失败，可继续使用';
          _error = true;
        });
        await Future.delayed(const Duration(seconds: 1));
        // 出错时也检查协议
        final prefs = await SharedPreferences.getInstance();
        final agreed = prefs.getBool(_agreedKey) ?? false;
        if (mounted) {
          setState(() {
            _needsAgreement = !agreed;
            _done = true;
          });
        }
      }
    }
  }

  /// 保存协议同意状态并进入主界面
  Future<void> _acceptAgreement() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_agreedKey, true);
    if (mounted) {
      setState(() => _needsAgreement = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // 完成且不需要同意协议 → 进入主界面
    if (_done && _needsAgreement == false) {
      return const _MainShell();
    }

    // 完成且需要同意协议 → 显示协议页
    if (_done && _needsAgreement == true) {
      return AgreementPage(
        isFirstLaunch: true,
        onAccepted: _acceptAgreement,
      );
    }

    // 加载中 → 启动动画
    final theme = Theme.of(context);
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.menu_book, size: 64, color: theme.colorScheme.primary),
            const SizedBox(height: 24),
            const SizedBox(
              width: 28, height: 28,
              child: CircularProgressIndicator(strokeWidth: 2.5),
            ),
            const SizedBox(height: 16),
            Text(
              _status,
              style: TextStyle(
                fontSize: 14,
                color: _error
                    ? theme.colorScheme.error
                    : theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 底部导航主壳
class _MainShell extends StatefulWidget {
  const _MainShell();

  @override
  State<_MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<_MainShell> {
  int _currentIndex = 0;

  /// 生词本页面的 GlobalKey，用于触发刷新
  final GlobalKey<VocabularyPageState> _vocabKey = GlobalKey();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _currentIndex,
        children: [
          ReaderPage(onWordSaved: () => _vocabKey.currentState?.refresh()),
          VocabularyPage(key: _vocabKey),
          const ReviewPage(),
          const AiChatPage(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _currentIndex,
        onDestinationSelected: (index) {
          setState(() => _currentIndex = index);
          // 切到生词本时刷新
          if (index == 1) {
            _vocabKey.currentState?.refresh();
          }
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.menu_book_outlined),
            selectedIcon: Icon(Icons.menu_book),
            label: '阅读',
          ),
          NavigationDestination(
            icon: Icon(Icons.bookmark_border),
            selectedIcon: Icon(Icons.bookmark),
            label: '生词本',
          ),
          NavigationDestination(
            icon: Icon(Icons.replay_outlined),
            selectedIcon: Icon(Icons.replay),
            label: '复习',
          ),
          NavigationDestination(
            icon: Icon(Icons.auto_awesome_outlined),
            selectedIcon: Icon(Icons.auto_awesome),
            label: 'AI 助手',
          ),
        ],
      ),
    );
  }
}
