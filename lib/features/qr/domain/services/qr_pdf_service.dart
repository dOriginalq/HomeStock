import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../../storage/domain/entities/storage_unit.dart';
import 'qr_identity.dart';

/// Generates a high-contrast printable PDF QR label for a [StorageUnit],
/// saves it to device storage, and automatically opens it for immediate printing.
abstract final class QrPdfService {
  /// Builds the PDF document bytes for [storageUnit].
  static Future<List<int>> buildLabelPdfBytes({
    required StorageUnit storageUnit,
    String? roomName,
  }) async {
    final doc = pw.Document(
      title: 'HomeStock QR Label - ${storageUnit.name}',
      author: 'HomeStock',
    );
    final payload = QrIdentity(id: storageUnit.qrId).toQrPayload();

    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(36),
        build: (context) => pw.Center(
          child: pw.Container(
            width: 320,
            padding: const pw.EdgeInsets.all(24),
            decoration: pw.BoxDecoration(
              border: pw.Border.all(color: PdfColors.black, width: 2.5),
              borderRadius: pw.BorderRadius.circular(14),
            ),
            child: pw.Column(
              mainAxisSize: pw.MainAxisSize.min,
              crossAxisAlignment: pw.CrossAxisAlignment.center,
              children: [
                pw.Text(
                  'HOMESTOCK STORAGE LABEL',
                  style: pw.TextStyle(
                    fontSize: 13,
                    fontWeight: pw.FontWeight.bold,
                    letterSpacing: 1.5,
                    color: PdfColors.green900,
                  ),
                ),
                pw.SizedBox(height: 8),
                pw.Divider(color: PdfColors.black, thickness: 1.5),
                pw.SizedBox(height: 12),
                pw.Text(
                  storageUnit.name.toUpperCase(),
                  textAlign: pw.TextAlign.center,
                  style: pw.TextStyle(
                    fontSize: 22,
                    fontWeight: pw.FontWeight.bold,
                    letterSpacing: 1,
                  ),
                ),
                pw.SizedBox(height: 4),
                pw.Text(
                  '${roomName ?? "Home"}  •  ${storageUnit.type}',
                  style: const pw.TextStyle(
                    fontSize: 12,
                    color: PdfColors.grey800,
                  ),
                ),
                pw.SizedBox(height: 20),
                pw.Container(
                  padding: const pw.EdgeInsets.all(12),
                  decoration: pw.BoxDecoration(
                    border: pw.Border.all(color: PdfColors.black, width: 1.5),
                    borderRadius: pw.BorderRadius.circular(8),
                  ),
                  child: pw.BarcodeWidget(
                    barcode: pw.Barcode.qrCode(
                      errorCorrectLevel: pw.BarcodeQRCorrectionLevel.high,
                    ),
                    data: payload,
                    width: 185,
                    height: 185,
                  ),
                ),
                pw.SizedBox(height: 16),
                pw.Container(
                  padding: const pw.EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 6,
                  ),
                  decoration: pw.BoxDecoration(
                    color: PdfColors.black,
                    borderRadius: pw.BorderRadius.circular(6),
                  ),
                  child: pw.Text(
                    storageUnit.qrId,
                    style: pw.TextStyle(
                      color: PdfColors.white,
                      fontSize: 16,
                      fontWeight: pw.FontWeight.bold,
                      letterSpacing: 2.5,
                    ),
                  ),
                ),
                pw.SizedBox(height: 12),
                pw.Text(
                  'Attach this label to the physical storage unit.\nScan with HomeStock to register position & view items.',
                  textAlign: pw.TextAlign.center,
                  style: const pw.TextStyle(
                    fontSize: 9,
                    color: PdfColors.grey700,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    return doc.save();
  }

  /// Saves the QR label PDF to Downloads (or app documents) and immediately
  /// opens it in the device's default PDF / Print viewer.
  ///
  /// Returns the saved file path on success.
  static Future<String> saveAndOpenLabelPdf({
    required StorageUnit storageUnit,
    String? roomName,
  }) async {
    final bytes = await buildLabelPdfBytes(
      storageUnit: storageUnit,
      roomName: roomName,
    );

    if (kIsWeb) {
      return 'HomeStock_QR_${storageUnit.qrId}.pdf';
    }

    return _saveAndOpen(bytes, 'HomeStock_QR_${storageUnit.qrId}.pdf');
  }

  /// Number of labels on one A4 page of [buildLabelSheetPdfBytes].
  static const int labelsPerPage = 8;

  /// Builds one PDF holding a label for every unit in [storageUnits], laid out
  /// two across and four down on A4.
  ///
  /// [roomNames] maps a room ID to the name printed on the label.
  static Future<List<int>> buildLabelSheetPdfBytes({
    required List<StorageUnit> storageUnits,
    Map<String, String> roomNames = const {},
  }) async {
    if (storageUnits.isEmpty) {
      throw ArgumentError.value(storageUnits, 'storageUnits', 'must not be empty');
    }
    final doc = pw.Document(title: 'HomeStock QR Labels', author: 'HomeStock');

    for (var start = 0; start < storageUnits.length; start += labelsPerPage) {
      final page = storageUnits.skip(start).take(labelsPerPage).toList();
      doc.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.all(28),
          build: (context) => pw.Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final unit in page)
                _buildSheetLabel(unit, roomNames[unit.roomId] ?? 'Home'),
            ],
          ),
        ),
      );
    }
    return doc.save();
  }

  static pw.Widget _buildSheetLabel(StorageUnit unit, String roomName) =>
      pw.Container(
        width: 262,
        height: 186,
        padding: const pw.EdgeInsets.all(12),
        decoration: pw.BoxDecoration(
          border: pw.Border.all(color: PdfColors.black, width: 1.5),
          borderRadius: pw.BorderRadius.circular(8),
        ),
        child: pw.Row(
          children: [
            pw.BarcodeWidget(
              barcode: pw.Barcode.qrCode(
                errorCorrectLevel: pw.BarcodeQRCorrectionLevel.high,
              ),
              data: QrIdentity(id: unit.qrId).toQrPayload(),
              width: 120,
              height: 120,
            ),
            pw.SizedBox(width: 12),
            pw.Expanded(
              child: pw.Column(
                mainAxisAlignment: pw.MainAxisAlignment.center,
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    unit.name,
                    maxLines: 3,
                    style: pw.TextStyle(
                      fontSize: 15,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                  pw.SizedBox(height: 6),
                  pw.Text(
                    '$roomName - ${unit.type}',
                    maxLines: 2,
                    style: const pw.TextStyle(fontSize: 10),
                  ),
                  pw.SizedBox(height: 10),
                  pw.Text(
                    unit.qrId,
                    style: pw.TextStyle(
                      fontSize: 11,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );

  /// Saves one PDF with a label for every unit and opens it for printing.
  ///
  /// Returns the saved file path on success.
  static Future<String> saveAndOpenLabelSheetPdf({
    required List<StorageUnit> storageUnits,
    Map<String, String> roomNames = const {},
  }) async {
    if (kIsWeb) {
      throw UnsupportedError('PDF export is not available in the web demo.');
    }
    final bytes = await buildLabelSheetPdfBytes(
      storageUnits: storageUnits,
      roomNames: roomNames,
    );
    final stamp = DateTime.now().millisecondsSinceEpoch;
    return _saveAndOpen(
      bytes,
      'HomeStock_QR_Labels_${storageUnits.length}_$stamp.pdf',
    );
  }

  /// Writes [bytes] to device storage as [fileName] and opens the file.
  static Future<String> _saveAndOpen(List<int> bytes, String fileName) async {
    File? savedFile;

    // 1. Try public Android Downloads folder first so the user can also find it
    //    easily in their Files / Downloads app.
    if (Platform.isAndroid) {
      try {
        final downloadsDir = Directory('/storage/emulated/0/Download');
        if (await downloadsDir.exists()) {
          final candidate = File('${downloadsDir.path}/$fileName');
          await candidate.writeAsBytes(bytes, flush: true);
          savedFile = candidate;
        }
      } catch (_) {
        // Scoped storage fallback below
      }
    }

    // 2. Fallback to app-specific external/documents directory (always writable).
    if (savedFile == null) {
      // getExternalStorageDirectory() exists only on Android and throws elsewhere.
      final dir = (Platform.isAndroid
              ? await getExternalStorageDirectory()
              : null) ??
          await getApplicationDocumentsDirectory();
      final candidate = File('${dir.path}/$fileName');
      await candidate.writeAsBytes(bytes, flush: true);
      savedFile = candidate;
    }

    // 3. Automatically open the PDF so the user can print immediately.
    await OpenFilex.open(savedFile.path, type: 'application/pdf');
    return savedFile.path;
  }
}
