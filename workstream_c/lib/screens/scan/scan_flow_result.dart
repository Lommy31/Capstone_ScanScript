/// Hasil alur Preview → Processing yang dikembalikan ke `AppShell`.
sealed class ScanFlowResult {
  const ScanFlowResult();
}

/// Pipeline selesai dan layar Hasil sudah dibuka.
/// [savedRecordId] `null` bila catatan gagal disimpan ke Riwayat.
class ScanFlowDone extends ScanFlowResult {
  const ScanFlowDone(this.savedRecordId);
  final String? savedRecordId;
}

/// Pengguna menekan "Ulangi": ambil foto lagi dari sumber yang sama.
class ScanFlowRetake extends ScanFlowResult {
  const ScanFlowRetake();
}

/// Pengguna menekan "Ganti gambar": pilih dari galeri.
class ScanFlowChangeImage extends ScanFlowResult {
  const ScanFlowChangeImage();
}
