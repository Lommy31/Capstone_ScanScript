import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

import 'config/app_config.dart';
import 'ocr/image_id.dart';
import 'ocr/ocr_engine.dart';
import 'ocr/ocr_evaluation_logger.dart';
import 'ocr/ocr_result.dart';
import 'ocr/ocr_result_sender.dart';
import 'ocr/paddle_ocr_engine.dart';
import 'services/preprocessing_client.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

    final config = await AppConfig.load();

    runApp(ScanScriptApp(config: config));
}

class ScanScriptApp extends StatelessWidget {
  final AppConfig config;

  const ScanScriptApp({super.key, required this.config});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'ScanScript',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF2563EB)),
        useMaterial3: true,
      ),
      home: ScanScriptHomePage(config: config),
    );
  }
}

class ScanScriptHomePage extends StatefulWidget {
  final AppConfig config;

  const ScanScriptHomePage({super.key, required this.config});

  @override
  State<ScanScriptHomePage> createState() => _ScanScriptHomePageState();
}

class _ScanScriptHomePageState extends State<ScanScriptHomePage> {
  final ImagePicker _picker = ImagePicker();

  // Workstream A preprocessing
  final PreprocessingClient _preprocessingClient = PreprocessingClient();

  File? _preprocessedImage;

  // Mode preprocessing: automatic atau manual.
  String _preprocessingMode = 'automatic';
  bool _isPreprocessedSampleImage = false;

  String _preprocessingMethod = 'deskew_contrast_binarization';

  String? _preprocessingWarning;
  String? _selectedMethod;
  double? _selectionScore;
  int _candidateCount = 0;

  String _currentImageId = newImageId();

  int? _preprocessingMs;

  late final OcrEngine _ocrEngine;

  // Workstream C: pengiriman hasil OCR
  late final OcrResultSender _ocrResultSender;

  bool _isSending = false;
  OcrSendResult? _sendResult;
  OcrResult? _pendingSendResult;

  @override
  void initState() {
    super.initState();

    _ocrEngine = PaddleOcrEngine(
      maxProcessingDuration: Duration(milliseconds: widget.config.ocrTimeoutMs),
    );

    _ocrResultSender = OcrResultSender();
  }

  File? _selectedImage;
  OcrResult? _result;
  bool _isProcessing = false;
  String? _errorMessage;

  Future<void> _pickImage() async {
    try {
      final XFile? image = await _picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 2500,
        maxHeight: 2500,
      );

      if (image == null || !mounted) return;

      setState(() {
        _selectedImage = File(image.path);
        _preprocessedImage = null;
        _result = null;
        _errorMessage = null;
        _sendResult = null;
        _pendingSendResult = null;
        _preprocessingWarning = null;
        _preprocessingMs = null;
        _selectedMethod = null;
        _selectionScore = null;
        _candidateCount = 0;
        _isPreprocessedSampleImage = false;
        _currentImageId = newImageId();
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _errorMessage = 'Gagal memilih gambar: $e';
      });
    }
  }

  Future<void> _fetchPreprocessedImage(int imageNumber) async {
    if (_isProcessing) return;

    setState(() {
      _errorMessage = null;
    });

    try {
      final baseUrl = AppConfig.preprocessingBaseUrl.replaceFirst(
        RegExp(r'/+$'),
        '',
      );

      final uri = Uri.parse('$baseUrl/preprocessed-image/$imageNumber');

      final response = await http.get(uri).timeout(const Duration(seconds: 10));

      if (response.statusCode != 200) {
        throw Exception('Server mengembalikan status ${response.statusCode}');
      }

      if (response.bodyBytes.isEmpty) {
        throw Exception('Server mengembalikan gambar kosong.');
      }

      final contentType = response.headers['content-type'] ?? '';

      if (!contentType.startsWith('image/')) {
        throw Exception(
          'Respons server bukan gambar. Content-Type: $contentType',
        );
      }

      final directory = await Directory.systemTemp.createTemp('scanscript_');

      final imageFile = File('${directory.path}/preprocessed.png');

      await imageFile.writeAsBytes(response.bodyBytes);

      if (!mounted) return;

      setState(() {
        _selectedImage = imageFile;
        _preprocessedImage = null;
        _result = null;
        _errorMessage = null;
        _sendResult = null;
        _pendingSendResult = null;
        _preprocessingWarning = null;
        _preprocessingMs = null;
        _selectedMethod = null;
        _selectionScore = null;
        _candidateCount = 0;
        _isPreprocessedSampleImage = true;
        _currentImageId = newImageId();
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _errorMessage = 'Gagal mengambil gambar dari Workstream A: $e';
      });
    }
  }

  Future<void> _recognizeText() async {
    if (_selectedImage == null || _isProcessing) return;

    setState(() {
      _isProcessing = true;
      _errorMessage = null;
      _preprocessingWarning = null;
      _preprocessedImage = null;
      _preprocessingMs = null;
      _selectedMethod = null;
      _selectionScore = null;
      _candidateCount = 0;
      _result = null;
      _sendResult = null;
      _pendingSendResult = null;
    });

    try {
      // Secara default gunakan gambar asli.
      File imageForOcr = _selectedImage!;
      String imageId = _currentImageId;

      // Gambar dari Workstream A sudah melalui preprocessing,
      // sehingga tidak diproses ulang. Gambar galeri menggunakan
      // salah satu dari dua mode: Automatic atau Manual.
      if (!_isPreprocessedSampleImage) {
        try {
          debugPrint(
            '[Preprocessing] Mode: $_preprocessingMode. '
            'Mengirim gambar ke Workstream A...',
          );

          final preprocessResult = _preprocessingMode == 'automatic'
              ? await _preprocessingClient.preprocessImageAuto(
                  imagePath: _selectedImage!.path,
                  imageId: imageId,
                )
              : await _preprocessingClient.preprocessImage(
                  imagePath: _selectedImage!.path,
                  imageId: imageId,
                  method: _preprocessingMethod,
                );

          final directory = await Directory.systemTemp.createTemp(
            'scanscript_',
          );

          final processedFile = File('${directory.path}/preprocessed.png');

          await processedFile.writeAsBytes(preprocessResult.imageBytes);

          imageForOcr = processedFile;

          if (preprocessResult.imageId.isNotEmpty) {
            imageId = preprocessResult.imageId;
          }

          if (!mounted) return;

          setState(() {
            _preprocessedImage = processedFile;
            _preprocessingMs = preprocessResult.preprocessingMs;
            _selectedMethod = preprocessResult.method;
            _selectionScore = preprocessResult.selectionScore;
            _candidateCount = preprocessResult.candidateCount;
          });

          debugPrint('[Preprocessing] Berhasil!');
          debugPrint('Mode: $_preprocessingMode');
          debugPrint('Selected Method: ${preprocessResult.method}');
          debugPrint('Selection Score: ${preprocessResult.selectionScore}');
          debugPrint('Candidate Count: ${preprocessResult.candidateCount}');
          debugPrint('Image ID: $imageId');
          debugPrint('Time: ${preprocessResult.preprocessingMs} ms');
        } on PoorQualityException catch (e) {
          if (!mounted) return;

          setState(() {
            _preprocessingWarning = e.message;
            _errorMessage =
                'Gambar tidak memenuhi persyaratan kualitas. '
                'Silakan pilih gambar lain.';
          });

          return;
        } on PreprocessingNetworkException catch (e) {
          debugPrint('[Preprocessing] Network error: ${e.message}');

          imageForOcr = _selectedImage!;

          if (!mounted) return;

          setState(() {
            _preprocessedImage = null;
            _preprocessingMs = null;
            _selectedMethod = null;
            _selectionScore = null;
            _candidateCount = 0;
            _preprocessingWarning =
                '${e.message} OCR dilanjutkan menggunakan gambar asli.';
          });
        } on PreprocessingTimeoutException catch (e) {
          debugPrint('[Preprocessing] Timeout: ${e.message}');

          imageForOcr = _selectedImage!;

          if (!mounted) return;

          setState(() {
            _preprocessedImage = null;
            _preprocessingMs = null;
            _selectedMethod = null;
            _selectionScore = null;
            _candidateCount = 0;
            _preprocessingWarning =
                '${e.message} OCR dilanjutkan menggunakan gambar asli.';
          });
        } on PreprocessingException catch (e) {
          debugPrint('[Preprocessing] Error: ${e.message}');

          if (!mounted) return;

          setState(() {
            _errorMessage = 'Preprocessing gagal: ${e.message}';
          });

          return;
        }
      }
      // OCR menggunakan PaddleOCR melalui Python backend.
      final result = await _ocrEngine.recognize(
        imagePath: imageForOcr.path,
        imageId: imageId,
      );

      // Simpan seluruh hasil OCR untuk evaluasi.
      try {
        final directory = await getApplicationDocumentsDirectory();

        final savedFile = await OcrEvaluationLogger.saveResult(
          result: result,
          directoryPath: '${directory.path}/ocr_evaluations',
        );

        debugPrint('[OCR Logger] Hasil tersimpan: ${savedFile.path}');
      } catch (e) {
        debugPrint('[OCR Logger] Gagal menyimpan hasil: $e');
      }

      // Tampilkan hasil OCR terlebih dahulu.
      if (!mounted) return;

      setState(() {
        _result = result;
        _pendingSendResult = result;
      });

      // Kirim hasil OCR ke Workstream C.
      await _sendOcrResult(result);

      debugPrint('========== OCR RESULT ==========');
      debugPrint(jsonEncode(result.toJson()));
      debugPrint('Status: ${result.status}');
      debugPrint('Average confidence: ${result.avgConfidence}');
      debugPrint('Jumlah baris: ${result.lines.length}');

      for (int i = 0; i < result.lines.length; i++) {
        final line = result.lines[i];

        debugPrint(
          'Baris ${i + 1}: ${line.text} | '
          'Confidence: ${line.confidence} | '
          'Low confidence: ${line.lowConfidence}',
        );
      }

      debugPrint('================================');

      if (!mounted) return;

      setState(() {
        if (result.status != 'success' && result.status != 'low_confidence') {
          _errorMessage = 'OCR belum berhasil. Status: ${result.status}';
        } else if (result.fullText.trim().isEmpty) {
          _errorMessage =
              'Teks tidak berhasil dikenali. Silakan coba gambar lain.';
        } else if (result.status == 'low_confidence' ||
            (result.avgConfidence != null &&
                result.avgConfidence! < widget.config.lowConfidenceThreshold)) {
          _errorMessage =
              'Hasil OCR memiliki tingkat keyakinan rendah. '
              'Silakan periksa kembali teks.';
        }
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _errorMessage = 'Terjadi kesalahan saat OCR: $e';
      });
    } finally {
      if (mounted) {
        setState(() {
          _isProcessing = false;
        });
      }
    }
  }

  Future<void> _sendOcrResult(OcrResult result) async {
    if (_isSending) return;

    setState(() {
      _isSending = true;
      _sendResult = null;
    });

    try {
      final sendResult = await _ocrResultSender.send(result);

      if (!mounted) return;

      setState(() {
        _sendResult = sendResult;
        _pendingSendResult = sendResult.success ? null : result;
      });

      debugPrint('[Workstream C] ${sendResult.message}');
      debugPrint('[Workstream C] HTTP: ${sendResult.statusCode}');
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _sendResult = OcrSendResult(
          success: false,
          message: 'Gagal mengirim hasil OCR: $e',
        );

        _pendingSendResult = result;
      });
    } finally {
      if (mounted) {
        setState(() {
          _isSending = false;
        });
      }
    }
  }

  Future<void> _retrySendOcrResult() async {
    final result = _pendingSendResult;

    if (result == null || _isSending) return;

    await _sendOcrResult(result);
  }

  @override
  void dispose() {
    _ocrEngine.close();
    _preprocessingClient.close();
    _ocrResultSender.close();

    super.dispose();
  }

  Widget _buildMetadataRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 155,
            child: Text(
              label,
              style: const TextStyle(fontSize: 12, color: Colors.black54),
            ),
          ),
          const Text(': '),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: Colors.white,
        title: const Row(
          children: [
            Icon(Icons.document_scanner_outlined, color: Color(0xFF2563EB)),
            SizedBox(width: 10),
            Text('ScanScript', style: TextStyle(fontWeight: FontWeight.bold)),
          ],
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 12),
              const Text(
                'Ubah gambar menjadi teks',
                style: TextStyle(fontSize: 27, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              const Text(
                'Pindai dokumen dan ekstrak teks '
                'menggunakan teknologi OCR.',
                style: TextStyle(
                  fontSize: 16,
                  color: Colors.black54,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 28),
              // Pengaturan preprocessing Workstream A
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: Colors.black12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Pengaturan Preprocessing',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    if (_isPreprocessedSampleImage) ...[
                      const SizedBox(height: 8),
                      const Text(
                        'Gambar dari Workstream A dianggap sudah diproses dan akan langsung diteruskan ke OCR.',
                        style: TextStyle(
                          color: Colors.black54,
                          fontSize: 12,
                          height: 1.4,
                        ),
                      ),
                    ],
                    const SizedBox(height: 8),
                    const Text(
                      'Pilih mode preprocessing',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 10),
                    SegmentedButton<String>(
                      segments: const [
                        ButtonSegment<String>(
                          value: 'automatic',
                          label: Text('Automatic'),
                          icon: Icon(Icons.auto_awesome),
                        ),
                        ButtonSegment<String>(
                          value: 'manual',
                          label: Text('Manual'),
                          icon: Icon(Icons.tune),
                        ),
                      ],
                      selected: {_preprocessingMode},
                      onSelectionChanged:
                          (_isProcessing || _isPreprocessedSampleImage)
                          ? null
                          : (selection) {
                              setState(() {
                                _preprocessingMode = selection.first;
                                _preprocessedImage = null;
                                _preprocessingMs = null;
                                _selectedMethod = null;
                                _selectionScore = null;
                                _candidateCount = 0;
                                _result = null;
                                _errorMessage = null;
                                _preprocessingWarning = null;
                                _sendResult = null;
                                _pendingSendResult = null;
                              });
                            },
                      showSelectedIcon: false,
                      style: const ButtonStyle(
                        visualDensity: VisualDensity.compact,
                      ),
                    ),
                    if (_preprocessingMode == 'automatic' &&
                        !_isPreprocessedSampleImage) ...[
                      const SizedBox(height: 8),
                      const Text(
                        'Sistem akan mencoba kandidat preprocessing dan memilih hasil terbaik secara otomatis.',
                        style: TextStyle(
                          color: Colors.black54,
                          fontSize: 12,
                          height: 1.4,
                        ),
                      ),
                    ],
                    if (_preprocessingMode == 'manual' &&
                        !_isPreprocessedSampleImage) ...[
                      const SizedBox(height: 16),
                      const Text(
                        'Metode preprocessing',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 8),
                      DropdownButtonFormField<String>(
                        initialValue: _preprocessingMethod,
                        decoration: const InputDecoration(
                          border: OutlineInputBorder(),
                          contentPadding: EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                        ),
                        items: const [
                          DropdownMenuItem(
                            value: 'original',
                            child: Text('Original'),
                          ),
                          DropdownMenuItem(
                            value: 'contrast',
                            child: Text('Contrast'),
                          ),
                          DropdownMenuItem(
                            value: 'binarization',
                            child: Text('Binarization'),
                          ),
                          DropdownMenuItem(
                            value: 'contrast_binarization',
                            child: Text('Contrast + Binarization'),
                          ),
                          DropdownMenuItem(
                            value: 'deskew',
                            child: Text('Deskew'),
                          ),
                          DropdownMenuItem(
                            value: 'deskew_contrast_binarization',
                            child: Text('Deskew + Contrast + Binarization'),
                          ),
                        ],
                        onChanged: _isProcessing
                            ? null
                            : (value) {
                                if (value != null) {
                                  setState(() {
                                    _preprocessingMethod = value;
                                    _preprocessedImage = null;
                                    _preprocessingMs = null;
                                    _selectedMethod = null;
                                    _selectionScore = null;
                                    _candidateCount = 0;
                                    _result = null;
                                    _errorMessage = null;
                                    _preprocessingWarning = null;
                                    _sendResult = null;
                                    _pendingSendResult = null;
                                  });
                                }
                              },
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 20),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: Colors.black12),
                ),
                child: Column(
                  children: [
                    if (_selectedImage == null) ...[
                      const Icon(
                        Icons.image_search_outlined,
                        size: 72,
                        color: Color(0xFF2563EB),
                      ),
                      const SizedBox(height: 16),
                      const Text(
                        'Mulai pemindaian',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Pilih gambar dokumen dari galeri '
                        'untuk mengenali teks di dalamnya.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.black54, height: 1.5),
                      ),
                    ] else ...[
                      ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: Image.file(
                          _selectedImage!,
                          width: double.infinity,
                          height: 240,
                          fit: BoxFit.contain,
                        ),
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'Gambar siap dipindai',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ],
                    const SizedBox(height: 20),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: _isProcessing ? null : _pickImage,
                        icon: const Icon(Icons.photo_library_outlined),
                        label: const Text('Pilih gambar'),
                      ),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: _isProcessing
                            ? null
                            : () async {
                                final imageNumber = await showDialog<int>(
                                  context: context,
                                  builder: (dialogContext) {
                                    return SimpleDialog(
                                      title: const Text('Pilih gambar'),
                                      children: List.generate(10, (index) {
                                        final number = index + 1;

                                        return SimpleDialogOption(
                                          onPressed: () {
                                            Navigator.pop(
                                              dialogContext,
                                              number,
                                            );
                                          },
                                          child: Text('Gambar $number'),
                                        );
                                      }),
                                    );
                                  },
                                );

                                if (!mounted) return;

                                if (imageNumber != null) {
                                  await _fetchPreprocessedImage(imageNumber);
                                }
                              },
                        icon: const Icon(Icons.cloud_download_outlined),
                        label: const Text('Ambil dari Workstream A'),
                      ),
                    ),
                    if (_selectedImage != null) ...[
                      const SizedBox(height: 8),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed: _isProcessing ? null : _recognizeText,
                          icon: _isProcessing
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.document_scanner),
                          label: Text(
                            _isProcessing
                                ? 'Sedang membaca teks...'
                                : 'Mulai OCR',
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (_preprocessingWarning != null) ...[
                const SizedBox(height: 16),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.orange.shade50,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.orange.shade200),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.warning_amber_rounded,
                        color: Colors.orange.shade800,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _preprocessingWarning!,
                          style: TextStyle(color: Colors.orange.shade900),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (_preprocessedImage != null) ...[
                const SizedBox(height: 20),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: Colors.black12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Hasil Preprocessing',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 12),
                      if (_selectedImage != null) ...[
                        const Text('Gambar asli'),
                        const SizedBox(height: 8),
                        Image.file(
                          _selectedImage!,
                          height: 180,
                          width: double.infinity,
                          fit: BoxFit.contain,
                        ),
                        const SizedBox(height: 16),
                      ],
                      const Text('Gambar setelah preprocessing'),
                      const SizedBox(height: 8),
                      Image.file(
                        _preprocessedImage!,
                        height: 180,
                        width: double.infinity,
                        fit: BoxFit.contain,
                      ),
                      const SizedBox(height: 12),
                      if (_selectedMethod != null)
                        _buildMetadataRow('Metode terpilih', _selectedMethod!),
                      if (_selectionScore != null)
                        _buildMetadataRow(
                          'Selection score',
                          _selectionScore!.toStringAsFixed(4),
                        ),
                      if (_preprocessingMode == 'automatic')
                        _buildMetadataRow(
                          'Jumlah kandidat',
                          '$_candidateCount',
                        ),
                      if (_preprocessingMs != null)
                        _buildMetadataRow(
                          'Waktu preprocessing',
                          '$_preprocessingMs ms',
                        ),
                      if (_selectedMethod == null && _isPreprocessedSampleImage)
                        const Text(
                          'Gambar diambil dari Workstream A dan tidak diproses ulang.',
                          style: TextStyle(fontSize: 12, color: Colors.black54),
                        ),
                    ],
                  ),
                ),
              ],
              if (_errorMessage != null) ...[
                const SizedBox(height: 16),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.red.shade50,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    _errorMessage!,
                    style: TextStyle(color: Colors.red.shade800),
                  ),
                ),
              ],
              if (_result != null) ...[
                const SizedBox(height: 24),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: Colors.black12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Row(
                        children: [
                          Icon(
                            Icons.text_snippet_outlined,
                            color: Color(0xFF2563EB),
                          ),
                          SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Hasil OCR',
                              style: TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Waktu pemrosesan: ${_result!.processingMs} ms',
                        style: const TextStyle(
                          fontSize: 12,
                          color: Colors.black54,
                        ),
                      ),
                      const Divider(height: 24),
                      SelectableText(
                        _result!.fullText.isEmpty
                            ? 'Tidak ada teks yang terdeteksi.'
                            : _result!.fullText,
                        style: const TextStyle(fontSize: 15, height: 1.6),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Jumlah baris: ${_result!.lines.length}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: Colors.black54,
                        ),
                      ),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton.icon(
                          onPressed: _result!.fullText.trim().isEmpty
                              ? null
                              : () async {
                                  final messenger = ScaffoldMessenger.of(
                                    context,
                                  );

                                  await Clipboard.setData(
                                    ClipboardData(text: _result!.fullText),
                                  );

                                  if (!mounted) return;

                                  messenger.showSnackBar(
                                    const SnackBar(
                                      content: Text('Teks berhasil disalin!'),
                                    ),
                                  );
                                },
                          icon: const Icon(Icons.copy_outlined),
                          label: const Text('Salin teks'),
                        ),
                      ),

                      const SizedBox(height: 12),

                      // Status pengiriman ke Workstream C
                      if (_sendResult != null) ...[
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              _sendResult!.success
                                  ? Icons.check_circle_outline
                                  : Icons.error_outline,
                              color: _sendResult!.success
                                  ? Colors.green
                                  : Colors.red,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                _sendResult!.message,
                                style: TextStyle(
                                  color: _sendResult!.success
                                      ? Colors.green.shade800
                                      : Colors.red.shade800,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],

                      if (_isSending) ...[
                        const SizedBox(height: 12),
                        const Row(
                          children: [
                            SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                            SizedBox(width: 8),
                            Text('Mengirim hasil ke Workstream C...'),
                          ],
                        ),
                      ],

                      if (_pendingSendResult != null && !_isSending) ...[
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            onPressed: _retrySendOcrResult,
                            icon: const Icon(Icons.refresh),
                            label: const Text('Kirim ulang hasil OCR'),
                          ),
                        ),
                      ],

                      const SizedBox(height: 8),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 24),
              const Center(
                child: Text(
                  'ScanScript • OCR Integration',
                  style: TextStyle(color: Colors.black45, fontSize: 12),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
