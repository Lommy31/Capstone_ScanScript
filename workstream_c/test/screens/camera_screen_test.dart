import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:workstream_c/app_routes.dart';
import 'package:workstream_c/app_scope.dart';
import 'package:workstream_c/screens/scan/camera_screen.dart';
import 'package:workstream_c/services/camera_service.dart';
import 'package:workstream_c/services/image_input_service.dart';
import 'package:workstream_c/theme/app_theme.dart';

import '../helpers.dart';

/// Host yang membuka layar kamera dan mencatat hasilnya.
class _Harness {
  _Harness({FakeCameraService? camera, FakeImageInput? input})
      : camera = camera ?? FakeCameraService(),
        input = input ?? FakeImageInput();

  final FakeCameraService camera;
  final FakeImageInput input;
  final results = <ImagePickResult?>[];

  Future<void> open(WidgetTester tester) async {
    usePhoneSize(tester);
    await tester.pumpWidget(
      AppScope(
        deps: buildDeps(camera: camera, imageInput: input),
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () async =>
                      results.add(await AppRoutes.openCamera(context)),
                  child: const Text('Buka'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Buka'));
    await settle(tester);
  }
}

GestureDetector _shutter(WidgetTester tester) => tester.widget<GestureDetector>(
      find.descendant(
        of: find.byKey(CameraScreen.shutterKey),
        matching: find.byType(GestureDetector),
      ).first,
    );

void main() {
  testWidgets('jepret → mengembalikan path foto & melepas kamera',
      (tester) async {
    final h = _Harness();
    await h.open(tester);

    await tester.tap(find.byKey(CameraScreen.shutterKey));
    await settle(tester);

    final result = h.results.single;
    expect(result, isA<ImagePicked>());
    expect((result as ImagePicked).path, '/tmp/kamera.jpg');
    expect(find.byType(CameraScreen), findsNothing);
    expect(h.camera.disposed, 1);
  });

  testWidgets('Galeri → batal memilih → tetap di kamera', (tester) async {
    final h = _Harness(input: FakeImageInput([const ImagePickCancelled()]));
    await h.open(tester);

    await tester.tap(find.text(CameraStrings.gallery));
    await settle(tester);

    expect(h.input.requests, [ImageSourceKind.gallery]);
    expect(find.byType(CameraScreen), findsOneWidget);
    expect(h.results, isEmpty);
  });

  testWidgets('Galeri → foto dipilih → dikembalikan', (tester) async {
    final h = _Harness(
      input: FakeImageInput([const ImagePicked('/tmp/galeri.jpg')]),
    );
    await h.open(tester);

    await tester.tap(find.text(CameraStrings.gallery));
    await settle(tester);

    expect((h.results.single as ImagePicked).path, '/tmp/galeri.jpg');
  });

  testWidgets('izin ditolak → kembali dengan PermissionDenied(camera)',
      (tester) async {
    final h = _Harness(
      camera: FakeCameraService(failure: const CameraPermissionDenied()),
    );
    await h.open(tester);

    final result = h.results.single;
    expect(result, isA<ImagePickPermissionDenied>());
    expect(
      (result as ImagePickPermissionDenied).source,
      ImageSourceKind.camera,
    );
  });

  testWidgets('kamera tidak tersedia → pesan, jepret nonaktif, Galeri jalan',
      (tester) async {
    final h = _Harness(
      camera: FakeCameraService(failure: const CameraUnavailable('dipakai')),
      input: FakeImageInput([const ImagePicked('/tmp/galeri.jpg')]),
    );
    await h.open(tester);

    expect(find.text(CameraStrings.unavailable), findsOneWidget);
    expect(_shutter(tester).onTap, isNull);

    await tester.tap(find.text(CameraStrings.gallery));
    await settle(tester);
    expect(h.results.single, isA<ImagePicked>());
  });

  testWidgets('jepret gagal → pesan, tetap di kamera & bisa coba lagi',
      (tester) async {
    final camera = FakeCameraService()..captureFails = true;
    final h = _Harness(camera: camera);
    await h.open(tester);

    await tester.tap(find.byKey(CameraScreen.shutterKey));
    await settle(tester);
    expect(find.text(CameraStrings.captureFailed), findsOneWidget);
    expect(h.results, isEmpty);

    camera.captureFails = false;
    await tester.tap(find.byKey(CameraScreen.shutterKey));
    await settle(tester);
    expect(h.results.single, isA<ImagePicked>());
  });

  testWidgets('tombol X → null', (tester) async {
    final h = _Harness();
    await h.open(tester);
    await tester.tap(find.byTooltip(CameraStrings.close));
    await settle(tester);
    expect(h.results.single, isNull);
  });

  testWidgets('tidak overflow di layar kecil', (tester) async {
    final h = _Harness();
    await h.open(tester);
    usePhoneSize(tester, logical: const Size(320, 568));
    await settle(tester);
    expect(find.byType(CameraScreen), findsOneWidget);
  });
}
