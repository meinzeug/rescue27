import 'dart:typed_data';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'core.dart';

/// Twelve 90 x 40 mm labels per A4 sheet. All content stays inside the marks.
/// A blank margin of at least five millimetres surrounds each 28 mm QR symbol.
Future<Uint8List> labelPdf({
  required String ownerId,
  required List<Json> items,
  required ByteData regular,
  required ByteData bold,
}) async {
  if (items.isEmpty ||
      items.any(
        (v) =>
            v['ownerId'] != ownerId ||
            parseDevice(deviceTag(v['code'] ?? '')) == null,
      )) {
    fail('Bitte wähle eigene Geräte mit gültigen Etiketten aus.');
  }
  final font = pw.Font.ttf(regular);
  final heavy = pw.Font.ttf(bold);
  final pdf = pw.Document(
    title: 'RESCUE27 - Geräteetiketten',
    author: 'RESCUE27',
    theme: pw.ThemeData.withFont(base: font, bold: heavy),
  );
  const mm = PdfPageFormat.mm;
  pw.Widget label(Json item) {
    final name = (item['name'] as String)
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final displayName = name.runes.length > 50
        ? '${String.fromCharCodes(name.runes.take(49))}…'
        : name;
    return pw.CustomPaint(
      painter: (canvas, size) {
        canvas.setLineWidth(0.55);
        for (final x in [0.0, size.x]) {
          for (final y in [0.0, size.y]) {
            canvas.drawLine(x, y, x + (x == 0 ? 1 : -1) * 3 * mm, y);
            canvas.drawLine(x, y, x, y + (y == 0 ? 1 : -1) * 3 * mm);
          }
        }
        canvas.strokePath();
      },
      child: pw.Container(
        width: 90 * mm,
        height: 40 * mm,
        padding: const pw.EdgeInsets.symmetric(horizontal: 5 * mm),
        child: pw.Row(
          children: [
            pw.BarcodeWidget(
              data: deviceTag(item['code']),
              barcode: pw.Barcode.qrCode(),
              width: 28 * mm,
              height: 28 * mm,
              drawText: false,
            ),
            pw.SizedBox(width: 6 * mm),
            pw.Expanded(
              child: pw.Column(
                mainAxisAlignment: pw.MainAxisAlignment.center,
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    'RESCUE27',
                    style: pw.TextStyle(
                      font: heavy,
                      letterSpacing: 1.55,
                      fontSize: 8,
                    ),
                  ),
                  pw.SizedBox(height: 2 * mm),
                  pw.Text(
                    displayName,
                    style: pw.TextStyle(
                      font: heavy,
                      fontSize: name.length > 27 ? 11 : 14,
                    ),
                    maxLines: 3,
                  ),
                  pw.SizedBox(height: 2 * mm),
                  pw.Text(
                    'Nr. ${item['number']}',
                    style: pw.TextStyle(
                      font: font,
                      fontSize: 10,
                      letterSpacing: 0.65,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  for (int start = 0; start < items.length; start += 12) {
    final page = items.skip(start).take(12).toList();
    final sheet = (start ~/ 12) + 1;
    pdf.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.symmetric(
          horizontal: 12 * mm,
          vertical: 10 * mm,
        ),
        build: (_) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(
                  'RESCUE27',
                  style: pw.TextStyle(
                    font: heavy,
                    fontSize: 12,
                    letterSpacing: 1.6,
                  ),
                ),
                pw.Text(
                  'Geräteetiketten    /    A4    /    $sheet von ${(items.length / 12).ceil()}',
                  style: const pw.TextStyle(fontSize: 9),
                ),
              ],
            ),
            pw.SizedBox(height: 5 * mm),
            for (int i = 0; i < page.length; i += 2) ...[
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  label(page[i]),
                  if (i + 1 < page.length) label(page[i + 1]),
                ],
              ),
              pw.SizedBox(height: 3.5 * mm),
            ],
            pw.Spacer(),
            pw.Text(
              'In Originalgröße drucken, an den Marken ausschneiden und am Gerät befestigen.',
              style: const pw.TextStyle(fontSize: 9),
            ),
          ],
        ),
      ),
    );
  }
  return pdf.save();
}
