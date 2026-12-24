import 'package:ascii_studio/main.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('start screen offers media, a blank card and a project', (
    tester,
  ) async {
    await tester.pumpWidget(const AsciiStudioApp());
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('ADD VIDEOS / PICTURES'), findsOneWidget);
    expect(find.text('BLANK CARD'), findsOneWidget);
    expect(find.text('OPEN PROJECT'), findsOneWidget);
  });
}
