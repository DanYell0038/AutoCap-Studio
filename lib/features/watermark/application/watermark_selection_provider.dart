import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Tracks the currently selected watermark box ID on the preview canvas and
/// inspector panel.
class WatermarkSelectionController extends Notifier<String?> {
  @override
  String? build() => null;

  void select(String? id) {
    state = id;
  }
}

final selectedWatermarkBoxIdProvider =
    NotifierProvider<WatermarkSelectionController, String?>(
      WatermarkSelectionController.new,
    );
