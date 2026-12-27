import 'package:dawr/core/presentation/status_news.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'StatusNews stays silent on initial status when isNew is false and announces subsequent changes',
    (tester) async {
      final announced = <bool>[];
      Widget build(Object? status) => MaterialApp(
        home: StatusNews(
          status: status,
          isNew: false,
          builder: (_, isNews) {
            announced.add(isNews);
            return Text('$status');
          },
        ),
      );

      await tester.pumpWidget(build(null));
      expect(announced.last, isFalse);

      await tester.pumpWidget(build('error'));
      expect(announced.last, isTrue);
    },
  );
}
