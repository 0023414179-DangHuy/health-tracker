
import 'package:flutter_test/flutter_test.dart';
import 'package:health_tracker/main.dart';

void main() {
  testWidgets('Health Tracker app displays home screen',
          (WidgetTester tester) async {
        await tester.pumpWidget(const HealthTrackerApp());

        expect(find.text('Sổ tay sức khỏe'), findsOneWidget);
        expect(find.text('Xin chào!'), findsOneWidget);
      });
}
