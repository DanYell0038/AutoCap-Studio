import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';

/// Immutable bounded undo/redo history stack with optional drag coalescing.
@immutable
class HistoryStack<T> {
  const HistoryStack({
    required this.present,
    this.past = const [],
    this.future = const [],
    this.limit = defaultLimit,
    this.lastCoalesceKey,
  }) : assert(limit > 0, 'limit must be positive');

  static const int defaultLimit = 100;

  final List<T> past;
  final T present;
  final List<T> future;
  final int limit;
  final String? lastCoalesceKey;

  bool get canUndo => past.isNotEmpty;
  bool get canRedo => future.isNotEmpty;

  /// Records [next] as the new present state.
  ///
  /// When [coalesceKey] matches the previous push's key, [present] is replaced
  /// in place without adding a new undo entry (so a slider drag undoes in one
  /// step).
  HistoryStack<T> push(T next, {String? coalesceKey}) {
    if (next == present) {
      return this;
    }

    if (coalesceKey != null && coalesceKey == lastCoalesceKey) {
      return HistoryStack<T>(
        past: past,
        present: next,
        limit: limit,
        lastCoalesceKey: coalesceKey,
      );
    }

    final updatedPast = List<T>.of(past)..add(present);
    if (updatedPast.length > limit) {
      updatedPast.removeRange(0, updatedPast.length - limit);
    }

    return HistoryStack<T>(
      past: List<T>.unmodifiable(updatedPast),
      present: next,
      limit: limit,
      lastCoalesceKey: coalesceKey,
    );
  }

  HistoryStack<T> undo() {
    if (!canUndo) {
      return this;
    }
    final nextPresent = past.last;
    final nextPast = List<T>.unmodifiable(past.sublist(0, past.length - 1));
    final nextFuture = List<T>.unmodifiable(<T>[present, ...future]);
    return HistoryStack<T>(
      past: nextPast,
      present: nextPresent,
      future: nextFuture,
      limit: limit,
    );
  }

  HistoryStack<T> redo() {
    if (!canRedo) {
      return this;
    }
    final nextPresent = future.first;
    final nextFuture = List<T>.unmodifiable(future.sublist(1));
    final nextPast = List<T>.unmodifiable(<T>[...past, present]);
    return HistoryStack<T>(
      past: nextPast,
      present: nextPresent,
      future: nextFuture,
      limit: limit,
    );
  }

  /// Ends any active coalescing sequence so the next push creates a new entry.
  HistoryStack<T> endCoalescing() {
    if (lastCoalesceKey == null) {
      return this;
    }
    return HistoryStack<T>(
      past: past,
      present: present,
      future: future,
      limit: limit,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is HistoryStack<T> &&
        other.present == present &&
        other.limit == limit &&
        other.lastCoalesceKey == lastCoalesceKey &&
        ListEquality<T>().equals(other.past, past) &&
        ListEquality<T>().equals(other.future, future);
  }

  @override
  int get hashCode => Object.hash(
    present,
    limit,
    lastCoalesceKey,
    ListEquality<T>().hash(past),
    ListEquality<T>().hash(future),
  );
}
