import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opencoder/api/models.dart';
import 'package:opencoder/widgets/question_sheet.dart';

void main() {
  QuestionRequest req({bool multiple = false, bool custom = false}) =>
      QuestionRequest(
        id: 'que_1',
        sessionID: 'ses_1',
        questions: [
          Question(
            question: '用哪个方案？',
            header: '选择方案',
            options: [
              QuestionOption(label: '方案A', description: '快'),
              QuestionOption(label: '方案B', description: '稳'),
            ],
            multiple: multiple,
            custom: custom,
          )
        ],
      );

  testWidgets('渲染问题与选项，单选提交收集标签', (tester) async {
    List<List<String>>? answers;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: QuestionSheet(
          request: req(),
          onAnswer: (a) => answers = a,
          onReject: () {},
        ),
      ),
    ));
    expect(find.text('选择方案'), findsOneWidget);
    expect(find.text('方案A'), findsOneWidget);
    expect(find.text('方案B'), findsOneWidget);

    await tester.tap(find.text('方案A'));
    await tester.pump();
    await tester.tap(find.text('提交'));
    expect(answers, [
      ['方案A']
    ]);
  });

  testWidgets('多选可勾选多个', (tester) async {
    List<List<String>>? answers;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: QuestionSheet(
          request: req(multiple: true),
          onAnswer: (a) => answers = a,
          onReject: () {},
        ),
      ),
    ));
    await tester.tap(find.text('方案A'));
    await tester.tap(find.text('方案B'));
    await tester.pump();
    await tester.tap(find.text('提交'));
    expect(answers, [
      ['方案A', '方案B']
    ]);
  });

  testWidgets('custom 时自定义文本并入答案', (tester) async {
    List<List<String>>? answers;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: QuestionSheet(
          request: req(custom: true),
          onAnswer: (a) => answers = a,
          onReject: () {},
        ),
      ),
    ));
    await tester.enterText(find.byType(TextField), '我自己来');
    await tester.tap(find.text('提交'));
    expect(answers, [
      ['我自己来']
    ]);
  });
}
