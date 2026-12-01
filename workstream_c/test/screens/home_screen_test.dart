import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:workstream_c/app.dart';
import 'package:workstream_c/app_scope.dart';
import 'package:workstream_c/data/demo_records.dart';
import 'package:workstream_c/data/history_repository.dart';
import 'package:workstream_c/screens/app_shell.dart';
import 'package:workstream_c/screens/home/home_controller.dart';
import 'package:workstream_c/screens/home/home_screen.dart';
import 'package:workstream_c/screens/result/result_screen.dart';
import 'package:workstream_c/screens/scan/camera_screen.dart';
import 'package:workstream_c/screens/scan/preview_screen.dart';
import 'package:workstream_c/services/camera_service.dart';
import 'package:workstream_c/services/image_input_service.dart';
import 'package:workstream_c/widgets/note_list.dart';
import 'package:workstream_c/widgets/skeleton_list.dart';

import '../helpers.dart';

void main() {
  group('Beranda – state daftar', () {
    testWidgets('Kosong: ilustrasi + "Belum ada catatan", tanpa "Terbaru"',
        (tester) async {
      usePhoneSize(tester);
      await pumpApp(tester, buildDeps());

      expect(find.text(HomeStrings.emptyTitle), findsOneWidget);
      expect(find.text(HomeStrings.emptyBody), findsOneWidget);
      // Revisi 1 Des: opsi galeri dipindah ke layar kamera.
      expect(find.text('Pilih dari galeri'), findsNothing);
      expect(find.text(HomeStrings.recent), findsNothing);
      expect(find.text(HomeStrings.tip), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Berisi catatan: maks. 3 terbaru, badge & label waktu',
        (tester) async {
      usePhoneSize(tester);
      final history = InMemoryHistoryRepository(demoRecords(fixedNow));
      await pumpApp(tester, buildDeps(history: history));

      expect(find.text(HomeStrings.tip), findsOneWidget);
      expect(find.text(HomeStrings.recent), findsOneWidget);
      expect(find.byType(NoteListItem), findsNWidgets(3));
      expect(find.textContaining('Fotosintesis adalah'), findsOneWidget);
      expect(find.textContaining('Hukum Ohm'), findsNothing,
          reason: 'catatan ke-4 tidak tampil di Beranda');
      expect(find.text('2 baris perlu dicek'), findsOneWidget);
      expect(find.text('14.05'), findsOneWidget);
      expect(find.text('Kemarin · 16.20'), findsOneWidget);
      expect(find.text(HomeStrings.newBadge), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Memuat: skeleton tampil selama repository belum selesai',
        (tester) async {
      usePhoneSize(tester);
      final history = ControllableHistoryRepository(demoRecords(fixedNow))
        ..gate = Completer<void>();
      await tester.pumpWidget(_app(buildDeps(history: history)));
      await tester.pump();

      expect(find.byType(SkeletonNoteList), findsOneWidget);
      expect(find.text(HomeStrings.tip), findsOneWidget);
      expect(find.byType(NoteListItem), findsNothing);

      history.gate?.complete();
      await settle(tester);
      expect(find.byType(SkeletonNoteList), findsNothing);
      expect(find.byType(NoteListItem), findsNWidgets(3));
    });

    testWidgets('Gagal memuat: pesan + "Coba lagi" memuat ulang',
        (tester) async {
      usePhoneSize(tester);
      final history = ControllableHistoryRepository(demoRecords(fixedNow))
        ..failuresLeft = 1;
      await pumpApp(tester, buildDeps(history: history));

      expect(find.text(HomeStrings.loadFailed), findsOneWidget);
      expect(find.text('Pindai'), findsOneWidget,
          reason: 'tetap bisa memindai walau riwayat gagal dimuat');

      await tester.tap(find.text(HomeStrings.retry));
      await settle(tester);

      expect(find.text(HomeStrings.loadFailed), findsNothing);
      expect(find.byType(NoteListItem), findsNWidgets(3));
    });

    testWidgets('Baru selesai scan: badge "Baru" & baris disorot',
        (tester) async {
      usePhoneSize(tester);
      final records = demoRecords(fixedNow);
      final deps = buildDeps(history: InMemoryHistoryRepository(records));
      final controller = HomeController(history: deps.history);
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        wrapWithScope(
          deps,
          HomeScreen(
            controller: controller,
            onOpenRecord: (_) {},
          ),
        ),
      );
      await controller.markJustScanned(records.first.id);
      await settle(tester);

      expect(find.text(HomeStrings.newBadge), findsOneWidget);
      expect(find.text('2 baris perlu dicek'), findsNothing,
          reason: 'badge "Baru" menggantikan badge cek di item baru');
      final item = tester.widget<NoteListItem>(
        find.byKey(ValueKey('recent-${records.first.id}')),
      );
      expect(item.highlighted, isTrue);

      controller.clearJustScanned();
      await settle(tester);
      expect(find.text(HomeStrings.newBadge), findsNothing);
    });

    testWidgets('Catatan tanpa teks tampil "(tidak ada teks)"', (tester) async {
      usePhoneSize(tester);
      final base = demoRecords(fixedNow).first;
      final empty = base.copyWith(editedText: '   ');
      await pumpApp(
        tester,
        buildDeps(history: InMemoryHistoryRepository([empty])),
      );
      expect(find.text(HomeStrings.noText), findsOneWidget);
    });

    testWidgets('Tap catatan membuka layar Hasil', (tester) async {
      usePhoneSize(tester);
      await pumpApp(
        tester,
        buildDeps(history: InMemoryHistoryRepository(demoRecords(fixedNow))),
      );
      await tester.tap(find.byType(NoteListItem).first);
      await settle(tester);
      // Sesi 3: placeholder Hasil diganti layar Hasil sungguhan.
      expect(find.byType(ResultScreen), findsOneWidget);
      expect(find.text('Hasil'), findsWidgets);
      expect(find.textContaining('Fotosintesis adalah'), findsWidgets);
    });
  });

  group('Beranda – alur ambil gambar', () {
    testWidgets('Pindai → layar kamera (bingkai, hint, Galeri, jepret)',
        (tester) async {
      usePhoneSize(tester);
      final camera = FakeCameraService();
      await pumpApp(tester, buildDeps(camera: camera));

      await tester.tap(find.text('Pindai'));
      await settle(tester);

      expect(find.byType(CameraScreen), findsOneWidget);
      expect(find.text(CameraStrings.hint), findsOneWidget);
      expect(find.text(CameraStrings.gallery), findsOneWidget);
      expect(find.byKey(CameraScreen.shutterKey), findsOneWidget);
      expect(camera.opened, 1);
    });

    testWidgets('Pindai → izin kamera ditolak → sheet → Buka Pengaturan',
        (tester) async {
      usePhoneSize(tester);
      final camera = FakeCameraService(failure: const CameraPermissionDenied());
      final settings = FakeSettingsLauncher();
      await pumpApp(tester, buildDeps(camera: camera, settings: settings));

      await tester.tap(find.text('Pindai'));
      await settle(tester);

      expect(find.byType(CameraScreen), findsNothing);
      expect(find.text(CaptureStrings.cameraDeniedTitle), findsOneWidget);
      expect(find.text(CaptureStrings.cameraDeniedBody), findsOneWidget);

      await tester.tap(inSheet(find.text(CaptureStrings.openSettings)));
      await settle(tester);

      expect(settings.calls, 1);
      expect(find.text(CaptureStrings.cameraDeniedTitle), findsNothing);
    });

    testWidgets('Izin kamera ditolak → "Pilih dari galeri" membuka galeri',
        (tester) async {
      usePhoneSize(tester);
      final input = FakeImageInput([const ImagePickCancelled()]);
      await pumpApp(
        tester,
        buildDeps(
          imageInput: input,
          camera: FakeCameraService(failure: const CameraPermissionDenied()),
        ),
      );

      await tester.tap(find.text('Pindai'));
      await settle(tester);
      await tester.tap(inSheet(find.text(CaptureStrings.pickGallery)));
      await settle(tester);

      expect(input.requests, [ImageSourceKind.gallery]);
      expect(find.byType(BottomSheet), findsNothing);
    });

    testWidgets('Sheet bisa ditutup dengan tombol X', (tester) async {
      usePhoneSize(tester);
      final input = FakeImageInput();
      await pumpApp(
        tester,
        buildDeps(
          imageInput: input,
          camera: FakeCameraService(failure: const CameraPermissionDenied()),
        ),
      );

      await tester.tap(find.text('Pindai'));
      await settle(tester);
      await tester.tap(inSheet(find.byIcon(Icons.close_rounded)));
      await settle(tester);

      expect(find.byType(BottomSheet), findsNothing);
      expect(input.requests, isEmpty);
    });

    testWidgets('Kamera → Galeri → gambar gagal dibuka → "Pilih gambar lain"',
        (tester) async {
      usePhoneSize(tester);
      final input = FakeImageInput([
        const ImagePickUnreadable(),
        const ImagePickCancelled(),
      ]);
      await pumpApp(tester, buildDeps(imageInput: input));

      await tester.tap(find.text('Pindai'));
      await settle(tester);
      await tester.tap(find.text(CameraStrings.gallery));
      await settle(tester);

      expect(find.text(CaptureStrings.unreadableTitle), findsOneWidget);
      expect(find.text(CaptureStrings.unreadableBody), findsOneWidget);

      await tester.tap(inSheet(find.text(CaptureStrings.pickAnother)));
      await settle(tester);

      expect(
        input.requests,
        [ImageSourceKind.gallery, ImageSourceKind.gallery],
      );
    });

    testWidgets('Tutup kamera → tetap di Beranda tanpa pesan',
        (tester) async {
      usePhoneSize(tester);
      await pumpApp(tester, buildDeps());

      await tester.tap(find.text('Pindai'));
      await settle(tester);
      await tester.tap(find.byTooltip(CameraStrings.close));
      await settle(tester);

      expect(find.byType(CameraScreen), findsNothing);
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
      expect(find.text(HomeStrings.emptyTitle), findsOneWidget);
    });

    testWidgets('Jepret → lanjut ke layar Preview', (tester) async {
      usePhoneSize(tester);
      final camera = FakeCameraService(capturePath: '/tmp/foto.jpg');
      await pumpApp(tester, buildDeps(camera: camera));

      await tester.tap(find.text('Pindai'));
      await settle(tester);
      await tester.tap(find.byKey(CameraScreen.shutterKey));
      await settle(tester);

      expect(camera.captures, 1);
      expect(find.byType(PreviewScreen), findsOneWidget);
      expect(find.text(PreviewStrings.title), findsOneWidget);
    });

    testWidgets('Kamera → Galeri → foto dipilih → layar Preview',
        (tester) async {
      usePhoneSize(tester);
      final input = FakeImageInput([const ImagePicked('/tmp/galeri.jpg')]);
      await pumpApp(tester, buildDeps(imageInput: input));

      await tester.tap(find.text('Pindai'));
      await settle(tester);
      await tester.tap(find.text(CameraStrings.gallery));
      await settle(tester);

      expect(input.requests, [ImageSourceKind.gallery]);
      expect(find.byType(PreviewScreen), findsOneWidget);
    });

    testWidgets('Preview "Ulangi" membuka kamera lagi', (tester) async {
      usePhoneSize(tester);
      final camera = FakeCameraService();
      await pumpApp(tester, buildDeps(camera: camera));

      await tester.tap(find.text('Pindai'));
      await settle(tester);
      await tester.tap(find.byKey(CameraScreen.shutterKey));
      await settle(tester);
      await tester.tap(find.text(PreviewStrings.retake));
      await settle(tester);

      expect(camera.opened, 2);
      expect(find.byType(CameraScreen), findsOneWidget);
      expect(find.byType(PreviewScreen), findsNothing);
    });

    testWidgets('Happy path: Pindai → jepret → Proses → Hasil; kembali → "Baru"',
        (tester) async {
      usePhoneSize(tester);
      final history = InMemoryHistoryRepository();
      await pumpApp(tester, buildDeps(history: history));

      await tester.tap(find.text('Pindai')); // tap 1
      await settle(tester);
      await tester.tap(find.byKey(CameraScreen.shutterKey)); // tap 2
      await settle(tester);
      await tester.tap(find.text(PreviewStrings.process)); // tap 3
      await settle(tester);

      expect(find.byType(ResultScreen), findsOneWidget);
      expect(await history.all(), hasLength(1));

      await tester.pageBack();
      await settle(tester);
      expect(find.text(HomeStrings.newBadge), findsOneWidget);
      expect(find.text(HomeStrings.emptyTitle), findsNothing);
    });
  });

  group('Beranda – layar kecil & aksesibilitas', () {
    for (final size in const [Size(320, 568), Size(412, 915)]) {
      testWidgets('tanpa overflow di ${size.width.toInt()}×${size.height.toInt()}',
          (tester) async {
        usePhoneSize(tester, logical: size);
        await pumpApp(
          tester,
          buildDeps(history: InMemoryHistoryRepository(demoRecords(fixedNow))),
        );
        expect(tester.takeException(), isNull);

        await pumpApp(tester, buildDeps());
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('tombol utama memenuhi ukuran sentuh minimum', (tester) async {
      usePhoneSize(tester);
      final handle = tester.ensureSemantics();
      await pumpApp(
        tester,
        buildDeps(history: InMemoryHistoryRepository(demoRecords(fixedNow))),
      );
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      handle.dispose();
    });

    testWidgets('teks memenuhi kontras minimum', (tester) async {
      usePhoneSize(tester);
      final handle = tester.ensureSemantics();
      await pumpApp(
        tester,
        buildDeps(history: InMemoryHistoryRepository(demoRecords(fixedNow))),
      );
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      handle.dispose();
    });
  });
}

Widget _app(AppDependencies deps) => ScanScriptApp(deps: deps);
