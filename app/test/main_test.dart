import 'package:flutter_test/flutter_test.dart';
import 'package:opencoder/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('App 冒烟：启动不崩溃', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const OpencoderApp());
    expect(find.byType(OpencoderApp), findsOneWidget);
  });
}
