import 'package:flutter/foundation.dart';

import '../../data/history_repository.dart';
import '../../models/ocr_result.dart';
import '../../models/preprocess_result.dart';
import '../../models/scan_record.dart';
import '../../services/confidence_flagger.dart';
import '../../services/photo_store.dart';
import '../../services/scan_pipeline.dart';

/// Status langkah preprocessing (server A).
enum PreprocessState {
  /// Foto sedang disalin / dirapikan.
  pending,

  /// Berhasil: ada foto "Hasil".
  ready,

  /// Server A tidak tersedia → foto asli tetap bisa diproses.
  unavailable,

  /// Foto ditolak ("Foto tidak bisa dirapikan") → harus foto ulang.
  rejected,

  /// Foto asal tidak bisa disalin/dibuka sama sekali.
  importFailed,
}

enum PreviewView { hasil, asli }

/// Tahap yang sedang ditampilkan panel Processing.
enum ProcessingStep { waitingPreprocess, recognizing }

/// Hasil menekan "Proses".
sealed class ProcessOutcome {
  const ProcessOutcome();
}

class ProcessSucceeded extends ProcessOutcome {
  const ProcessSucceeded(this.record, {required this.saved});
  final ScanRecord record;
  final bool saved;
}

class ProcessTimedOut extends ProcessOutcome {
  const ProcessTimedOut();
}

class ProcessFailed extends ProcessOutcome {
  const ProcessFailed(this.kind);
  final ScanFailureKind kind;
}

/// Dibatalkan pengguna ("Batal" / tombol kembali).
class ProcessCancelled extends ProcessOutcome {
  const ProcessCancelled();
}

/// State layar Preview + Processing.
class PreviewController extends ChangeNotifier {
  PreviewController({
    required this.imageId,
    required this.sourcePath,
    required ScanPipeline pipeline,
    required PhotoStore photoStore,
    required HistoryRepository history,
    required ConfidenceFlagger flagger,
    required DateTime Function() clock,
  })  : _pipeline = pipeline,
        _photoStore = photoStore,
        _history = history,
        _flagger = flagger,
        _clock = clock;

  final String imageId;

  /// Path dari kamera/galeri (bisa di cache; disalin ke folder app).
  final String sourcePath;

  final ScanPipeline _pipeline;
  final PhotoStore _photoStore;
  final HistoryRepository _history;
  final ConfidenceFlagger _flagger;
  final DateTime Function() _clock;

  PreprocessState _preprocessState = PreprocessState.pending;
  PreviewView _view = PreviewView.hasil;
  String? _originalPath;
  PreprocessResult? _preprocess;
  Future<void>? _preparing;
  bool _processing = false;
  ProcessingStep _step = ProcessingStep.waitingPreprocess;
  int _runToken = 0;
  bool _persisted = false;
  bool _keepPhotos = false;

  /// Foto yang terakhir dikirim ke OCR (bbox baris mengacu ke foto ini).
  String? _ocrImagePath;
  bool _disposed = false;

  PreprocessState get preprocessState => _preprocessState;
  PreviewView get view => _view;
  bool get isProcessing => _processing;
  ProcessingStep get processingStep => _step;

  /// `true` setelah catatan tersimpan; foto tidak boleh dibersihkan lagi.
  bool get isPersisted => _persisted;

  /// Foto yang ditampilkan saat ini (salinan di folder app bila sudah ada).
  String get displayedPath {
    final processed = _preprocess?.processedImagePath;
    if (_view == PreviewView.hasil && processed != null) return processed;
    return _originalPath ?? sourcePath;
  }

  /// Toggle Hasil/Asli hanya aktif bila foto hasil perapian ada.
  bool get canToggle =>
      !_processing && _preprocessState == PreprocessState.ready;

  bool get canProcess =>
      !_processing &&
      _preprocessState != PreprocessState.rejected &&
      _preprocessState != PreprocessState.importFailed;

  /// Menyalin foto lalu menjalankan preprocessing di latar belakang.
  Future<void> start() => _preparing ??= _prepare();

  Future<void> _prepare() async {
    try {
      _originalPath = await _photoStore.importOriginal(sourcePath, imageId);
    } catch (e) {
      debugPrint('Gagal menyalin foto: $e');
      _setPreprocess(PreprocessState.importFailed);
      return;
    }
    _notify();

    try {
      final result = await _pipeline.preprocess(
        imageId: imageId,
        originalImagePath: _originalPath ?? sourcePath,
      );
      _preprocess = result;
      _view = PreviewView.hasil;
      _setPreprocess(PreprocessState.ready);
    } on ScanPipelineException catch (e) {
      debugPrint('Preprocessing gagal: $e');
      _view = PreviewView.asli;
      _setPreprocess(
        e.kind == ScanFailureKind.rejected
            ? PreprocessState.rejected
            : PreprocessState.unavailable,
      );
    } catch (e) {
      debugPrint('Preprocessing gagal: $e');
      _view = PreviewView.asli;
      _setPreprocess(PreprocessState.unavailable);
    }
  }

  void selectView(PreviewView view) {
    if (!canToggle || _view == view) return;
    _view = view;
    _notify();
  }

  /// Menjalankan OCR. Tidak pernah melempar; semua kegagalan menjadi
  /// [ProcessOutcome].
  Future<ProcessOutcome> process() async {
    if (_processing) return const ProcessCancelled();
    final token = ++_runToken;
    _processing = true;
    _step = ProcessingStep.waitingPreprocess;
    _notify();

    try {
      await start();
      if (token != _runToken || _disposed) return const ProcessCancelled();
      if (!canProcessIgnoringBusy) {
        return _finish(token, const ProcessFailed(ScanFailureKind.rejected));
      }

      _step = ProcessingStep.recognizing;
      _notify();

      final ocrImagePath = displayedPath;
      _ocrImagePath = ocrImagePath;
      final ocr = await _pipeline.recognize(
        imageId: imageId,
        imagePath: ocrImagePath,
      );
      if (token != _runToken || _disposed) return const ProcessCancelled();

      switch (ocr.status) {
        case OcrStatus.ok:
          final record = _buildRecord(ocr);
          final saved = await _save(record);
          return _finish(token, ProcessSucceeded(record, saved: saved));
        case OcrStatus.timeout:
          return _finish(token, const ProcessTimedOut());
        case OcrStatus.error:
          return _finish(token, const ProcessFailed(ScanFailureKind.failed));
      }
    } on ScanPipelineException catch (e) {
      debugPrint('OCR gagal: $e');
      if (token != _runToken || _disposed) return const ProcessCancelled();
      return _finish(
        token,
        e.kind == ScanFailureKind.timeout
            ? const ProcessTimedOut()
            : ProcessFailed(e.kind),
      );
    } catch (e) {
      debugPrint('OCR gagal: $e');
      if (token != _runToken || _disposed) return const ProcessCancelled();
      return _finish(token, const ProcessFailed(ScanFailureKind.failed));
    }
  }

  bool get canProcessIgnoringBusy =>
      _preprocessState != PreprocessState.rejected &&
      _preprocessState != PreprocessState.importFailed;

  ProcessOutcome _finish(int token, ProcessOutcome outcome) {
    if (token == _runToken) {
      _processing = false;
      _notify();
    }
    return outcome;
  }

  /// "Batal": hasil OCR yang datang belakangan diabaikan. (Job di server B
  /// tetap berjalan sampai selesai; B tidak menyediakan pembatalan.)
  void cancelProcessing() {
    if (!_processing) return;
    _runToken++;
    _processing = false;
    _notify();
  }

  /// "Ketik sendiri" setelah gagal/timeout: simpan catatan tanpa teks agar
  /// pengguna bisa mengetik manual di layar Hasil.
  Future<ProcessSucceeded> createManualRecord(OcrStatus status) async {
    final record = _buildRecord(
      OcrResult.failed(imageId: imageId, status: status),
    );
    final saved = await _save(record);
    return ProcessSucceeded(record, saved: saved);
  }

  ScanRecord _buildRecord(OcrResult ocr) {
    final now = _clock();
    final processed = _preprocess?.processedImagePath;
    // Bila OCR dijalankan pada foto asli (toggle "Asli"), jangan simpan foto
    // hasil perapian: layar Hasil memetakan bbox ke foto utama catatan, dan
    // bbox itu mengacu ke foto asli.
    final ocrUsedOriginal =
        _ocrImagePath != null && _ocrImagePath != processed;
    return ScanRecord(
      id: imageId,
      createdAt: now,
      updatedAt: now,
      ocrResult: ocr,
      originalImagePath: _originalPath ?? sourcePath,
      processedImagePath:
          (processed != null && processed != _originalPath && !ocrUsedOriginal)
              ? processed
              : null,
      flaggedLineCount: _flagger.countFlagged(ocr),
    );
  }

  Future<bool> _save(ScanRecord record) async {
    try {
      await _history.save(record);
      _persisted = true;
      return true;
    } catch (e) {
      debugPrint('Gagal menyimpan ke Riwayat: $e');
      return false;
    }
  }

  /// Catatan sudah diteruskan ke layar Hasil (walau mungkin gagal disimpan):
  /// fotonya masih dipakai, jangan dihapus.
  void keepPhotos() => _keepPhotos = true;

  /// Hapus salinan foto bila layar ditinggalkan tanpa menghasilkan catatan.
  Future<void> discardIfUnsaved() async {
    if (_persisted || _keepPhotos) return;
    await _photoStore.deleteScan(imageId);
  }

  void _setPreprocess(PreprocessState state) {
    _preprocessState = state;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _runToken++;
    super.dispose();
  }
}
