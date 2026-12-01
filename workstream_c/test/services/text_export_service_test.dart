import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:workstream_c/services/text_export_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('TxtExport.encode', () {
    test('UTF-8 tanpa BOM, karakter non-ASCII utuh', () {
      const text = 'Kadar CO₂ naik\nRéaksi “terang” — ATP\nαβγ ✓ 漢字 😀';
      final bytes = TxtExport.encode(text);

      expect(bytes.take(3), isNot([0xEF, 0xBB, 0xBF]), reason: 'tanpa BOM');
      expect(utf8.decode(bytes), '$text\n');
      // "₂" = 3 byte UTF-8 (E2 82 82), bukan '?' / Latin-1.
      expect(
        bytes.toList().join(','),
        contains([0xE2, 0x82, 0x82].join(',')),
      );
    });

    test('akhir baris dinormalkan ke \\n dan diakhiri satu baris baru', () {
      expect(utf8.decode(TxtExport.encode('a\r\nb\rc')), 'a\nb\nc\n');
      expect(utf8.decode(TxtExport.encode('a\n')), 'a\n');
      expect(TxtExport.encode(''), isEmpty);
    });
  });

  group('TxtExport.fileName', () {
    final at = DateTime(2026, 11, 23, 14, 5);

    test('dari baris pertama, aman untuk sistem file', () {
      expect(
        TxtExport.fileName('\n  Fotosintesis adalah proses/kimia: x\nlain', at),
        'ScanScript_Fotosintesis-adalah-proses_20261123-1405.txt',
      );
    });

    test('teks tanpa huruf ASCII → nama default', () {
      expect(TxtExport.fileName('漢字 ✓', at), 'ScanScript_20261123-1405.txt');
      expect(TxtExport.fileName('', at), 'ScanScript_20261123-1405.txt');
    });
  });

  group('PlatformTextExportService (channel dipalsukan)', () {
    const channel = MethodChannel('scanscript/export');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    tearDown(() => messenger.setMockMethodCallHandler(channel, null));

    test('berhasil → lokasi dari Android; argumen berisi nama & byte', () async {
      MethodCall? received;
      messenger.setMockMethodCallHandler(channel, (call) async {
        received = call;
        return 'Download/ScanScript/a.txt';
      });

      final bytes = TxtExport.encode('Halo é');
      final location = await const PlatformTextExportService()
          .saveTxt(fileName: 'a.txt', bytes: bytes);

      expect(location, 'Download/ScanScript/a.txt');
      expect(received?.method, 'saveTxt');
      final args = received?.arguments as Map<Object?, Object?>;
      expect(args['fileName'], 'a.txt');
      expect(args['bytes'], isA<Uint8List>());
    });

    Future<ExportFailureKind?> failWith(Object Function() thrower) async {
      messenger.setMockMethodCallHandler(channel, (_) async => thrower());
      try {
        await const PlatformTextExportService()
            .saveTxt(fileName: 'a.txt', bytes: Uint8List(1));
        return null;
      } on ExportException catch (e) {
        return e.kind;
      }
    }

    test('izin ditolak / penuh / lainnya dipetakan', () async {
      expect(
        await failWith(() => throw PlatformException(code: 'permission_denied')),
        ExportFailureKind.permissionDenied,
      );
      expect(
        await failWith(() => throw PlatformException(code: 'storage_full')),
        ExportFailureKind.storageFull,
      );
      expect(
        await failWith(() => throw PlatformException(code: 'io_error')),
        ExportFailureKind.failed,
      );
    });

    test('lokasi kosong → gagal', () async {
      expect(await failWith(() => ''), ExportFailureKind.failed);
    });

    test('tanpa implementasi platform → gagal, tidak crash', () async {
      // Tanpa mock handler sama sekali → MissingPluginException.
      await expectLater(
        const PlatformTextExportService()
            .saveTxt(fileName: 'a.txt', bytes: Uint8List(1)),
        throwsA(
          isA<ExportException>()
              .having((e) => e.kind, 'kind', ExportFailureKind.failed),
        ),
      );
    });

    test('salin memakai Clipboard Flutter', () async {
      String? copied;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map<Object?, Object?>)['text'] as String?;
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );

      await const PlatformTextExportService().copyToClipboard('Teks CO₂');
      expect(copied, 'Teks CO₂');
    });
  });
}
