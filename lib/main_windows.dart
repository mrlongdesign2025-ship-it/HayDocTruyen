import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart' show databaseFactory;
// Chỉ bản Windows cần SQLite đi kèm. Lúc dựng bản Windows, gói này được chuyển sang
// dependencies (xem .github/workflows/windows.yml) để APK và IPA không phải mang theo.
// ignore: depend_on_referenced_packages
import 'package:sqflite_common_ffi/sqflite_ffi.dart' show databaseFactoryFfi, sqfliteFfiInit;

import 'main.dart' as app;
import 'services/web_env.dart';

/// Điểm khởi động của bản Windows.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  try {
    await prepareWebView(p.join((await getApplicationSupportDirectory()).path, 'web'));
  } catch (e) {
    debugPrint('Không mở được WebView2: $e'); // vẫn đọc, nghe và tải truyện được
  }
  await app.main();
}
