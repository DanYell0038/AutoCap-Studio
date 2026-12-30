import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/model_manager_service.dart';
import '../domain/asr_model_manifest.dart';

/// Lifecycle states of the offline English ASR model bundle.
enum ModelInstallStatus {
  checking,
  notInstalled,
  downloading,
  installed,
  error,
}

@immutable
class ModelManagerState {
  const ModelManagerState({
    this.status = ModelInstallStatus.checking,
    this.installedPaths,
    this.stageMessage = '',
    this.progress = 0.0,
    this.downloadedBytes = 0,
    this.totalBytes = 0,
    this.partialBytesOnDisk = 0,
    this.errorMessage,
  });

  final ModelInstallStatus status;
  final InstalledAsrModelPaths? installedPaths;
  final String stageMessage;
  final double progress;
  final int downloadedBytes;
  final int totalBytes;
  final int partialBytesOnDisk;
  final String? errorMessage;

  bool get isInstalled =>
      status == ModelInstallStatus.installed && installedPaths != null;
  bool get isDownloading => status == ModelInstallStatus.downloading;

  ModelManagerState copyWith({
    ModelInstallStatus? status,
    InstalledAsrModelPaths? installedPaths,
    bool clearInstalled = false,
    String? stageMessage,
    double? progress,
    int? downloadedBytes,
    int? totalBytes,
    int? partialBytesOnDisk,
    String? errorMessage,
    bool clearError = false,
  }) {
    return ModelManagerState(
      status: status ?? this.status,
      installedPaths: clearInstalled
          ? null
          : (installedPaths ?? this.installedPaths),
      stageMessage: stageMessage ?? this.stageMessage,
      progress: progress ?? this.progress,
      downloadedBytes: downloadedBytes ?? this.downloadedBytes,
      totalBytes: totalBytes ?? this.totalBytes,
      partialBytesOnDisk: partialBytesOnDisk ?? this.partialBytesOnDisk,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

class ModelManagerController extends Notifier<ModelManagerState> {
  final ModelManagerService _service = ModelManagerService();

  @override
  ModelManagerState build() {
    Future<void>.microtask(refresh);
    return ModelManagerState(totalBytes: AsrModelManifest.totalDownloadBytes);
  }

  Future<void> refresh() async {
    try {
      final installed = await _service.inspectInstalledModel();
      if (installed != null) {
        state = ModelManagerState(
          status: ModelInstallStatus.installed,
          installedPaths: installed,
          stageMessage: 'Model installed and verified',
          progress: 1.0,
          downloadedBytes: installed.diskUsageBytes,
          totalBytes: AsrModelManifest.totalDownloadBytes,
        );
      } else {
        final partial = await _service.partialDownloadedBytes();
        state = ModelManagerState(
          status: ModelInstallStatus.notInstalled,
          partialBytesOnDisk: partial,
          downloadedBytes: partial,
          totalBytes: AsrModelManifest.totalDownloadBytes,
          progress: partial > 0
              ? (partial / AsrModelManifest.totalDownloadBytes).clamp(0.0, 0.9)
              : 0.0,
        );
      }
    } catch (_) {
      // Headless unit/widget tests without path_provider platform channel.
      state = ModelManagerState(
        status: ModelInstallStatus.notInstalled,
        totalBytes: AsrModelManifest.totalDownloadBytes,
      );
    }
  }

  Future<InstalledAsrModelPaths?> downloadModel() async {
    if (state.isDownloading) return null;
    state = state.copyWith(
      status: ModelInstallStatus.downloading,
      stageMessage: 'Starting download…',
      clearError: true,
    );

    try {
      final paths = await _service.downloadAndInstall(
        onProgress: (p) {
          state = state.copyWith(
            status: ModelInstallStatus.downloading,
            stageMessage: p.stage,
            progress: p.fraction,
            downloadedBytes: p.downloadedBytes,
            totalBytes: p.totalBytes,
          );
        },
      );
      state = ModelManagerState(
        status: ModelInstallStatus.installed,
        installedPaths: paths,
        stageMessage: 'Model ready',
        progress: 1.0,
        downloadedBytes: paths.diskUsageBytes,
        totalBytes: AsrModelManifest.totalDownloadBytes,
      );
      return paths;
    } on ModelDownloadCancelledException {
      await refresh();
      return null;
    } catch (error) {
      final partial = await _service.partialDownloadedBytes();
      state = state.copyWith(
        status: ModelInstallStatus.error,
        partialBytesOnDisk: partial,
        errorMessage: '$error',
      );
      return null;
    }
  }

  void cancelDownload() {
    _service.cancelDownload();
  }

  Future<void> deleteModel() async {
    await _service.deleteModel();
    state = ModelManagerState(
      status: ModelInstallStatus.notInstalled,
      totalBytes: AsrModelManifest.totalDownloadBytes,
    );
  }
}

final modelManagerProvider =
    NotifierProvider<ModelManagerController, ModelManagerState>(
      ModelManagerController.new,
    );
