import 'package:flutter_test/flutter_test.dart';
import 'package:conkframe/main.dart';

void main() {
  testWidgets('ConkFrame topbar tampil', (tester) async {
    await tester.pumpWidget(const ConkFrameApp());
    expect(find.text('ConkFrame'), findsOneWidget);
    expect(find.text('Ambil Frame'), findsOneWidget);
    expect(find.text('Potong Video'), findsOneWidget);
  });
}
