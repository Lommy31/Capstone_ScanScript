import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../data/history_repository.dart';
import '../../models/bounding_box.dart';
import '../../models/scan_record.dart';
import '../../services/confidence_flagger.dart';
import '../../services/flag_tracker.dart';
import '../../services/photo_store.dart';
import '../../services/text_export_service.dart';
import '../../widgets/highlight_text_controller.dart';

enum SaveStatus {
  /// Semua perubahan sudah ada di Riwayat.
  saved,

  /// Ada editan yang menunggu disimpan otomatis.
  pending,

  /// Sedang menulis ke Riwayat.
  saving,

  /// Gagal menyimpan; perlu "Coba lagi".
  failed,
}

/// State layar Hasil: editor, sorotan baris bertanda, autosave, ekspor.
class ResultController extends ChangeNotifier {
  ResultController({
    required ScanRecord record,
    required bool persisted,
    required HistoryRepository history,
    required ConfidenceFlagger flagger,
    required TextExportService exporter,
    required DateTime Function() clock,
    PhotoStore? photoStore,
    bool startTyping = false,
    this.autosaveDelay = const Duration(milliseconds: 800),
  })  : _record = record,
        _persisted = persisted,
        _history = history,
        _exporter = exporter,
        _clock = clock,
        _typing = startTyping,
        initiallyEmpty = record.text.trim().isEmpty,
        tracker = FlagTracker(flagger: flagger, ocr: record.ocrResult) {
    text = HighlightTextController(text: record.text, tracker: tracker);
    _savedText = record.text;
    _lastText = record.text;
    text.addListener(_onTextChanged);
    _status = persisted ? SaveStatus.saved : SaveStatus.pending;
    if (!persisted) unawaited(_saveNow());
    if (photoStore != null) unawaited(_checkPhoto(photoStore));
  }

  final HistoryRepository _history;
  final TextExportService _exporter;
  final DateTime Function() _clock;

  /// Jeda sebelum autosave setelah pengguna berhenti mengetik.
  final Duration autosaveDelay;

  final FlagTracker tracker;
  late final HighlightTextController text;

  /// Catatan dibuka tanpa teks (OCR kosong / "Ketik sendiri").
  final bool initiallyEmpty;

  ScanRecord _record;
  bool _persisted;
  late String _savedText;
  String _lastText = '';
  FlaggedSpan? _lastActive;
  bool _typing;
  late SaveStatus _status;
  Timer? _debounce;
  Future<bool>? _inflight;
  bool _disposed = false;
  bool _photoMissing = false;

  /// Foto catatan sudah tidak ada di HP (dihapus dari luar app).
  bool get photoMissing => _photoMissing;

  Future<void> _checkPhoto(PhotoStore store) async {
    final path = _record.thumbnailPath;
    if (path.isEmpty) return;
    final exists = await store.exists(path);
    if (!exists && !_disposed) {
      _photoMissing = true;
      _notify();
    }
  }

  ScanRecord get record => _record;
  SaveStatus get saveStatus => _status;
  String get currentText => text.text;
  bool get hasText => currentText.trim().isNotEmpty;

  /// Tampilkan state "Tidak ada teks terdeteksi" alih-alih editor.
  bool get showEmptyState => initiallyEmpty && !_typing && !hasText;

  bool get flaggingEnabled => tracker.enabled;
  int get remainingFlags => text.flaggedSpans.length;
  int get initialFlags => tracker.initialCount;
  FlaggedSpan? get activeSpan => text.activeSpan;

  /// Kotak baris aktif di foto (untuk disorot), bila ada.
  BoundingBox? get activeBox {
    final span = activeSpan;
    return span == null ? null : tracker.bboxOf(span.ocrLineIndex);
  }

  bool get hasUnsavedChanges =>
      !_persisted || currentText != _savedText || _status == SaveStatus.failed;

  /// "Ketik sendiri" di state kosong.
  void startTyping() {
    if (_typing) return;
    _typing = true;
    _notify();
  }

  void _onTextChanged() {
    final current = text.text;
    final active = text.activeSpan;
    final textChanged = current != _lastText;
    _lastText = current;
    if (textChanged && current != _savedText) {
      _status = SaveStatus.pending;
      _debounce?.cancel();
      _debounce = Timer(autosaveDelay, () => unawaited(_saveNow()));
      _notify();
    } else if (textChanged || active != _lastActive) {
      _notify();
    }
    _lastActive = active;
  }

  /// Menyimpan sekarang juga (dipakai saat keluar layar). `true` bila semua
  /// perubahan sudah tersimpan.
  Future<bool> flush() async {
    _debounce?.cancel();
    if (!hasUnsavedChanges) return true;
    return _saveNow();
  }

  /// "Coba lagi" setelah gagal menyimpan.
  Future<bool> retrySave() => _saveNow();

  Future<bool> _saveNow() async {
    final running = _inflight;
    if (running != null) {
      await running;
      if (!hasUnsavedChanges) return true;
    }
    final future = _write();
    _inflight = future;
    try {
      return await future;
    } finally {
      if (identical(_inflight, future)) _inflight = null;
    }
  }

  Future<bool> _write() async {
    final snapshot = currentText;
    final updated = _record.copyWith(
      editedText: snapshot == _record.ocrResult.fullText &&
              _record.editedText == null
          ? null
          : snapshot,
      updatedAt: _clock(),
      flaggedLineCount: tracker.countIn(snapshot),
    );
    _status = SaveStatus.saving;
    _notify();
    try {
      await _history.save(updated);
    } catch (e) {
      debugPrint('Gagal menyimpan editan: $e');
      _status = SaveStatus.failed;
      _notify();
      return false;
    }
    _record = updated;
    _persisted = true;
    _savedText = snapshot;
    _status =
        currentText == snapshot ? SaveStatus.saved : SaveStatus.pending;
    _notify();
    return _status == SaveStatus.saved;
  }

  // ---------------------------------------------------------------------------
  // Ekspor (selalu memakai teks editor terbaru)
  // ---------------------------------------------------------------------------

  Future<void> copy() => _exporter.copyToClipboard(currentText);

  /// Mengembalikan lokasi file; melempar [ExportException] bila gagal.
  Future<String> saveTxt() {
    final snapshot = currentText;
    return _exporter.saveTxt(
      fileName: TxtExport.fileName(snapshot, _clock()),
      bytes: TxtExport.encode(snapshot),
    );
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _debounce?.cancel();
    text.removeListener(_onTextChanged);
    text.dispose();
    super.dispose();
  }
}
