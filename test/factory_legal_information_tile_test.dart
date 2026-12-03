import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:taste_ai/widgets/factory_legal_information_tile.dart';

void main() {
  testWidgets('legal information is offline and explicitly provisional', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: FactoryLegalInformationTile())),
    );
    expect(find.text('Privacy, data and support'), findsOneWidget);
    await tester.tap(find.text('Privacy, data and support'));
    await tester.pumpAndSettle();
    expect(find.text('About your data'), findsOneWidget);
    expect(find.textContaining('Technical overview only'), findsOneWidget);
    expect(find.textContaining('GitHub Issues are public'), findsOneWidget);
    expect(find.text('Copy support link'), findsOneWidget);
  });
}
