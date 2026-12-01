import 'package:flutter_test/flutter_test.dart';
import 'package:workstream_c/screens/home/home_screen.dart';

import 'helpers.dart';

void main() {
  testWidgets('App terbuka di Beranda dengan navigasi bawah', (tester) async {
    usePhoneSize(tester);
    await pumpApp(tester, buildDeps());

    expect(find.text(HomeStrings.brand), findsOneWidget);
    expect(find.text('Beranda'), findsOneWidget);
    expect(find.text('Pindai'), findsOneWidget);
    expect(find.text('Riwayat'), findsOneWidget);
  });

  testWidgets('Tab Riwayat bisa dibuka lalu kembali ke Beranda',
      (tester) async {
    usePhoneSize(tester);
    await pumpApp(tester, buildDeps());

    await tester.tap(find.text('Riwayat'));
    await settle(tester);
    expect(find.text(HomeStrings.brand), findsNothing);

    await tester.tap(find.text('Beranda'));
    await settle(tester);
    expect(find.text(HomeStrings.brand), findsOneWidget);
  });
}
