import 'dart:io';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'app_scope.dart';
import 'data/db.dart';
import 'models.dart';
import 'screens/explore_screen.dart';
import 'screens/home_screen.dart';
import 'screens/library_screen.dart';
import 'screens/profile_screen.dart';
import 'services/background.dart';
import 'services/narration.dart';
import 'services/neural_speaker.dart';
import 'services/page_fetcher.dart';
import 'services/phrase_store.dart';
import 'services/settings.dart';
import 'services/starter.dart';
import 'services/stats.dart';
import 'services/voices.dart';
import 'ui/theme.dart';
import 'ui/widgets.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(const ['CVDICT, hanviet-pinyin-wordlist, jieba'], await rootBundle.loadString('assets/dict/LICENSES.txt'));
    yield LicenseEntryWithLineBreaks(const ['Be Vietnam Pro'], await rootBundle.loadString('assets/fonts/OFL-BeVietnamPro.txt'));
    yield LicenseEntryWithLineBreaks(const ['Literata'], await rootBundle.loadString('assets/fonts/OFL-Literata.txt'));
    for (final f in const ['Lora', 'Bitter', 'Nunito', 'Lexend']) {
      yield LicenseEntryWithLineBreaks([f], await rootBundle.loadString('assets/fonts/OFL-$f.txt'));
    }
    yield LicenseEntryWithLineBreaks(const ['Giọng đọc tải thêm'], await rootBundle.loadString('assets/dict/VOICES.txt'));
  });
  final dir = await getApplicationSupportDirectory();
  final db = await LibraryDb.open(dir.path);
  await addStarterBooks(db);
  final settings = Settings(db, DeviceSecretStore());
  await settings.load();
  final voices = VoiceStore(p.join(dir.path, 'giong'));
  final device = DeviceSpeaker();
  final tmp = Directory(p.join((await getTemporaryDirectory()).path, 'doc'));
  if (tmp.existsSync()) tmp.deleteSync(recursive: true); // âm thanh tạm của lần chạy trước
  final s = Services(
    db: db,
    fetcher: PageFetcher(),
    settings: settings,
    voices: voices,
    phrases: PhraseStore(
      p.join(dir.path, 'cumtu.hdtp'),
      bundled: () async {
        try {
          return await rootBundle.load('assets/dict/cumtu.hdtp.gz');
        } catch (_) {
          return null; // bản cài không đóng kèm kho cụm từ
        }
      },
    ),
    deviceVoices: device.voices,
    speaker: VoiceRouter(settings, voices, device, NeuralSpeaker(voices, DeviceAudioOut(), tmp.path, asset: rootBundle.load)),
  );
  runApp(ReaderApp(services: s));
  s.warmUp();
  BackgroundDownloads(s.novels, db);
  s.novels.resume().then((_) => s.novels.fillGenres()).ignore();
  try {
    await NarrationHandler.attach(s.narration);
  } catch (e) {
    debugPrint('Không nối được điều khiển trên màn hình khoá: $e');
  }
}

class ReaderApp extends StatelessWidget {
  const ReaderApp({super.key, required this.services});
  final Services services;

  @override
  Widget build(BuildContext context) => AppScope(
    services: services,
    child: MaterialApp(
      title: 'HayDocTruyen',
      debugShowCheckedModeBanner: false,
      theme: appTheme(),
      // Trên Windows: kéo các kệ truyện bằng chuột như vuốt tay.
      scrollBehavior: const MaterialScrollBehavior().copyWith(dragDevices: PointerDeviceKind.values.toSet()),
      builder: (_, child) => AnnotatedRegion(value: SystemUiOverlayStyle.dark.copyWith(statusBarColor: Colors.transparent, systemNavigationBarColor: Colors.transparent), child: child!),
      home: const HomeShell(),
    ),
  );
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});
  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _tab = 0;
  List<Book>? _books;
  List<(String, String)> _bookmarks = const [];
  ReadingStats _stats = ReadingStats.from(const []);
  Listenable? _source;

  /// Quay lại app thì tải tiếp những truyện đang tải dở.
  late final _life = AppLifecycleListener(onResume: () => AppScope.of(context).novels.resume().ignore());

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_source != null) return;
    final s = AppScope.of(context);
    _source = Listenable.merge([s.novels, s.changed])..addListener(_load);
    _life;
    _load();
  }

  @override
  void dispose() {
    _life.dispose();
    _source?.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final db = AppScope.of(context).db;
    final b = await db.books();
    final m = await db.bookmarks();
    final l = await db.readingLog();
    if (!mounted) return;
    setState(() {
      _books = b;
      _bookmarks = m;
      _stats = ReadingStats.from(l);
    });
  }

  void _open(int i) {
    FocusScope.of(context).unfocus();
    setState(() => _tab = i);
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final books = _books;
    if (books == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    return PopScope(
      canPop: _tab == 0,
      onPopInvokedWithResult: (did, _) {
        if (!did) _open(0);
      },
      child: Scaffold(
        body: Stack(
          children: [
            Positioned.fill(
              child: ListenableBuilder(
                listenable: AppScope.of(context).settings,
                builder: (_, _) => switch (_tab) {
                  0 => HomeScreen(books: books, stats: _stats, onTab: _open),
                  1 => ExploreScreen(bookmarks: _bookmarks),
                  2 => LibraryScreen(books: books, onTab: _open),
                  _ => ProfileScreen(stats: _stats, bookCount: books.length),
                },
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 14 + MediaQuery.paddingOf(context).bottom,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [const MiniPlayer(), PillNav(index: _tab, onTap: _open)],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
