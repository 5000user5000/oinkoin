import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybank/start-screen.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('the app opens when the data is ready', (tester) async {
    StartScreen.hold();
    StartScreen.hold();
    expect(binding.sendFramesToEngine, isFalse);
    StartScreen.release();
    expect(binding.sendFramesToEngine, isTrue);
    StartScreen.release();
    expect(binding.sendFramesToEngine, isTrue);
  });

  testWidgets('the app opens even when the data never comes', (tester) async {
    StartScreen.hold();
    await tester.pumpWidget(const SizedBox());
    expect(binding.sendFramesToEngine, isFalse);
    await tester.pump(const Duration(seconds: 2));
    expect(binding.sendFramesToEngine, isTrue);
  });
}
