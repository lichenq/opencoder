import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opencoder/main.dart';

void main() {
  testWidgets('app builds and shows placeholder', (tester) async {
    await tester.pumpWidget(const OpencoderApp());
    expect(find.byType(Scaffold), findsOneWidget);
  });
}
