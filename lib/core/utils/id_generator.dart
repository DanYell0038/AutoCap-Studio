int _idCounter = 0;

/// Generates a unique, monotonic ID with the given [prefix].
String newId(String prefix) {
  _idCounter += 1;
  return '${prefix}_${DateTime.now().microsecondsSinceEpoch}_$_idCounter';
}
