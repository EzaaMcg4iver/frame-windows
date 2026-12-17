import 'dart:ui';
import 'package:flutter_test/flutter_test.dart';
import 'package:conkframe/main.dart';

void main() {
  testWidgets('ConkFrame topbar + inspector tampil', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const ConkFrameApp());
    expect(find.text('ConkFrame'), findsOneWidget);
    expect(find.text('Buka MP4'), findsOneWidget);
    expect(find.text('Frame'), findsOneWidget);
    expect(find.text('Potong'), findsOneWidget);
    expect(find.text('Simpan Frame'), findsOneWidget);
    expect(find.text('Ambil Batch'), findsOneWidget);
  });
}
