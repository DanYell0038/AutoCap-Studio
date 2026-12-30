import 'package:autocap_studio/core/utils/history_stack.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('HistoryStack', () {
    test('push, undo, and redo step through states', () {
      var stack = const HistoryStack<int>(present: 0);
      stack = stack.push(1).push(2);

      expect(stack.present, 2);
      expect(stack.canUndo, isTrue);
      expect(stack.canRedo, isFalse);

      stack = stack.undo();
      expect(stack.present, 1);
      expect(stack.canRedo, isTrue);

      stack = stack.undo();
      expect(stack.present, 0);
      expect(stack.canUndo, isFalse);

      // Extra undo is a no-op.
      expect(stack.undo().present, 0);

      stack = stack.redo();
      expect(stack.present, 1);
      stack = stack.redo();
      expect(stack.present, 2);
      expect(stack.canRedo, isFalse);
      // Extra redo is a no-op.
      expect(stack.redo().present, 2);
    });

    test('push clears redo branch', () {
      var stack = const HistoryStack<int>(present: 0).push(1).push(2).undo();
      expect(stack.canRedo, isTrue);

      stack = stack.push(99);
      expect(stack.present, 99);
      expect(stack.canRedo, isFalse);
      expect(stack.undo().present, 1);
    });

    test('pushing equal value is a no-op', () {
      const initial = HistoryStack<String>(present: 'a');
      final next = initial.push('a');
      expect(identical(next, initial), isTrue);
      expect(next.canUndo, isFalse);
    });

    test('drops oldest entries beyond limit', () {
      var stack = const HistoryStack<int>(present: 0);
      for (var i = 1; i <= 105; i++) {
        stack = stack.push(i);
      }

      expect(stack.past.length, 100);
      expect(stack.past.first, 5);
      expect(stack.present, 105);
    });

    test('coalescing replaces present so drag undoes in one step', () {
      var stack = const HistoryStack<double>(present: 1.0);
      stack = stack
          .push(1.1, coalesceKey: 'drag')
          .push(1.2, coalesceKey: 'drag')
          .push(1.5, coalesceKey: 'drag');

      expect(stack.past.length, 1);
      expect(stack.present, 1.5);

      stack = stack.undo();
      expect(stack.present, 1.0);
      expect(stack.canUndo, isFalse);
    });

    test('endCoalescing forces next push to create new undo entry', () {
      final stack = const HistoryStack<double>(present: 1.0)
          .push(1.2, coalesceKey: 'drag')
          .endCoalescing()
          .push(1.4, coalesceKey: 'drag');

      expect(stack.past.length, 2);
      expect(stack.undo().present, 1.2);
      expect(stack.undo().undo().present, 1.0);
    });
  });
}
