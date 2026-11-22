
import 'package:flutter_test/flutter_test.dart';
import 'package:workstream_b/config/app_config.dart';
import 'package:workstream_b/main.dart';

void main() {
  testWidgets('ScanScript menampilkan halaman utama', (tester) async {
    const config = AppConfig(
      lowConfidenceThreshold: 0.65,
      ocrTimeoutMs: 4000,
      maxSkewCorrectionDeg: 15.0,
    );

    await tester.pumpWidget(
      const ScanScriptApp(config: config),
    );

    expect(find.text('Ubah gambar menjadi teks'), findsOneWidget);
  });
}
