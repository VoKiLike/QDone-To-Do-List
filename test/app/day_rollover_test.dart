import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/app/day_rollover.dart';

void main() {
  test(
    'resume immediately before midnight cannot suppress next day refresh',
    () {
      final before = DateTime(2026, 12, 31, 23, 59, 59, 900);
      final after = DateTime(2027, 1, 1);
      expect(after.difference(before), const Duration(milliseconds: 100));
      expect(shouldReloadExternalState(before, after), isTrue);
      expect(
        shouldReloadExternalState(
          after,
          after.add(const Duration(milliseconds: 100)),
        ),
        isFalse,
      );
    },
  );

  test('same day repeated resume is debounced, clock rewind is not', () {
    final now = DateTime(2026, 12, 22, 14);
    expect(shouldReloadExternalState(null, now), isTrue);
    expect(
      shouldReloadExternalState(
        now,
        now.add(const Duration(milliseconds: 1900)),
      ),
      isFalse,
    );
    expect(
      shouldReloadExternalState(now, now.add(const Duration(seconds: 2))),
      isTrue,
    );
    expect(
      shouldReloadExternalState(now, now.subtract(const Duration(minutes: 10))),
      isTrue,
    );
  });
}
