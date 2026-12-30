import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

/// Report मधला एक तक्ता. पहिली ओळ = headings. Cell मध्ये String किंवा int.
typedef ReportTable = List<List<Object>>;

/// Attendance report ची PDF / Excel file बनवणे, download आणि share करणे.
class AttendanceExport {
  static Future<Uint8List> pdf(
      String title,
      String subtitle,
      List<ReportTable> tables,
      ) async {
    final doc = pw.Document();
    // जास्त columns (महिन्याचा register) असतील तर आडवं (landscape) पान.
    final wide = tables.any((t) => t.first.length > 8);
    doc.addPage(
      pw.MultiPage(
        pageFormat: wide ? PdfPageFormat.a4.landscape : PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(24),
        maxPages: 100,
        build: (context) => [
          pw.Text(
            title,
            style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 4),
          pw.Text(subtitle, style: const pw.TextStyle(fontSize: 11)),
          if (wide) ...[
            pw.SizedBox(height: 2),
            pw.Text(
              'P = Present, A = Absent, L = Late, - = Not marked',
              style: const pw.TextStyle(fontSize: 8),
            ),
          ],
          for (final table in tables) ...[
            pw.SizedBox(height: 12),
            table.first.length > 8 ? _register(table) : _table(table),
          ],
        ],
      ),
    );
    return doc.save();
  }

  static pw.Widget _table(ReportTable table) => pw.TableHelper.fromTextArray(
    headers: [for (final c in table.first) '$c'],
    data: [
      for (final row in table.skip(1)) [for (final c in row) '$c'],
    ],
    headerStyle: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold),
    headerDecoration: const pw.BoxDecoration(color: PdfColors.grey300),
    cellStyle: const pw.TextStyle(fontSize: 9),
    cellAlignment: pw.Alignment.centerLeft,
  );

  /// Register: Roll, Name, तारखा..., P, A, L, %. 31 दिवस एका पानावर बसतात.
  static pw.Widget _register(ReportTable table) {
    final n = table.first.length;
    return pw.TableHelper.fromTextArray(
      headers: [for (final c in table.first) '$c'],
      data: [
        for (final row in table.skip(1)) [for (final c in row) '$c'],
      ],
      columnWidths: {
        0: const pw.FixedColumnWidth(24),
        1: const pw.FlexColumnWidth(),
        for (var i = 2; i < n - 4; i++) i: const pw.FixedColumnWidth(17),
        for (var i = n - 4; i < n - 1; i++) i: const pw.FixedColumnWidth(20),
        n - 1: const pw.FixedColumnWidth(30),
      },
      headerStyle: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold),
      headerDecoration: const pw.BoxDecoration(color: PdfColors.grey300),
      headerPadding: const pw.EdgeInsets.all(2),
      cellPadding: const pw.EdgeInsets.all(2),
      cellStyle: const pw.TextStyle(fontSize: 8),
      cellAlignment: pw.Alignment.center,
      cellAlignments: {1: pw.Alignment.centerLeft},
      // Absent लाल, Late केशरी.
      textStyleBuilder: (column, value, row) {
        if (column < 2 || column >= n - 4) return null;
        if (value == 'A') {
          return pw.TextStyle(
            fontSize: 8,
            fontWeight: pw.FontWeight.bold,
            color: PdfColors.red,
          );
        }
        if (value == 'L') {
          return const pw.TextStyle(fontSize: 8, color: PdfColors.orange800);
        }
        return null;
      },
    );
  }

  /// खरी .xlsx file (एक sheet).
  static Uint8List excel(
      String title,
      String subtitle,
      List<ReportTable> tables,
      ) {
    final archive = Archive();
    xlsxParts(title, subtitle, tables).forEach((name, xml) {
      final bytes = utf8.encode(xml);
      archive.addFile(ArchiveFile(name, bytes.length, bytes));
    });
    final List<int>? zipped = ZipEncoder().encode(archive);
    return Uint8List.fromList(zipped!);
  }

  static String _escape(String v) => v
      .replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F]'), '')
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;');

  /// 0 -> A, 25 -> Z, 26 -> AA ...
  static String _column(int i) => i < 26
      ? String.fromCharCode(65 + i)
      : '${_column(i ~/ 26 - 1)}${_column(i % 26)}';

  /// xlsx च्या आतल्या XML files.
  static Map<String, String> xlsxParts(
      String title,
      String subtitle,
      List<ReportTable> tables,
      ) {
    final rows = StringBuffer();
    var r = 0;

    void add(List<Object> cells, {bool bold = false}) {
      r++;
      rows.write('<row r="$r">');
      for (var i = 0; i < cells.length; i++) {
        final ref = '${_column(i)}$r';
        final style = bold ? ' s="1"' : '';
        final value = cells[i];
        if (value is int) {
          rows.write('<c r="$ref"$style><v>$value</v></c>');
        } else {
          rows.write(
            '<c r="$ref"$style t="inlineStr"><is><t>'
                '${_escape('$value')}</t></is></c>',
          );
        }
      }
      rows.write('</row>');
    }

    add([title], bold: true);
    add([subtitle]);
    for (final table in tables) {
      add([]);
      add(table.first, bold: true);
      for (final row in table.skip(1)) {
        add(row);
      }
    }

    // Register साठी तारखांचे columns अरुंद.
    final n = tables.first.first.length;
    final cols = n > 8
        ? '<col min="1" max="1" width="8" customWidth="1"/>'
        '<col min="2" max="2" width="24" customWidth="1"/>'
        '<col min="3" max="$n" width="5" customWidth="1"/>'
        : '<col min="1" max="1" width="16" customWidth="1"/>'
        '<col min="2" max="2" width="24" customWidth="1"/>'
        '<col min="3" max="6" width="18" customWidth="1"/>';

    const head = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>';
    const main = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main';
    const rel =
        'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
    const pack = 'http://schemas.openxmlformats.org/package/2006';
    const type = 'application/vnd.openxmlformats-officedocument.spreadsheetml';

    return {
      '[Content_Types].xml':
      '$head<Types xmlns="$pack/content-types">'
          '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
          '<Default Extension="xml" ContentType="application/xml"/>'
          '<Override PartName="/xl/workbook.xml" ContentType="$type.sheet.main+xml"/>'
          '<Override PartName="/xl/worksheets/sheet1.xml" ContentType="$type.worksheet+xml"/>'
          '<Override PartName="/xl/styles.xml" ContentType="$type.styles+xml"/>'
          '</Types>',
      '_rels/.rels':
      '$head<Relationships xmlns="$pack/relationships">'
          '<Relationship Id="rId1" Type="$rel/officeDocument" Target="xl/workbook.xml"/>'
          '</Relationships>',
      'xl/workbook.xml':
      '$head<workbook xmlns="$main" xmlns:r="$rel">'
          '<sheets><sheet name="Attendance" sheetId="1" r:id="rId1"/></sheets>'
          '</workbook>',
      'xl/_rels/workbook.xml.rels':
      '$head<Relationships xmlns="$pack/relationships">'
          '<Relationship Id="rId1" Type="$rel/worksheet" Target="worksheets/sheet1.xml"/>'
          '<Relationship Id="rId2" Type="$rel/styles" Target="styles.xml"/>'
          '</Relationships>',
      'xl/styles.xml':
      '$head<styleSheet xmlns="$main">'
          '<fonts count="2"><font><sz val="11"/><name val="Calibri"/></font>'
          '<font><b/><sz val="11"/><name val="Calibri"/></font></fonts>'
          '<fills count="2"><fill><patternFill patternType="none"/></fill>'
          '<fill><patternFill patternType="gray125"/></fill></fills>'
          '<borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders>'
          '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
          '<cellXfs count="2"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>'
          '<xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1"/></cellXfs>'
          '<cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles>'
          '</styleSheet>',
      'xl/worksheets/sheet1.xml':
      '$head<worksheet xmlns="$main">'
          '<cols>$cols</cols>'
          '<sheetData>$rows</sheetData></worksheet>',
    };
  }

  /// Phone मध्ये कुठे save करायचं ते teacher निवडतो. true = save झाली.
  static Future<bool> download(String fileName, Uint8List bytes) async {
    final path = await FilePicker.saveFile(fileName: fileName, bytes: bytes);
    return path != null;
  }

  /// WhatsApp / Email वगैरेवर पाठवण्यासाठी share sheet उघडतो.
  static Future<void> share(
      String fileName,
      Uint8List bytes,
      String message,
      ) async {
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/$fileName');
    await file.writeAsBytes(bytes, flush: true);
    await SharePlus.instance.share(
      ShareParams(files: [XFile(file.path)], text: message),
    );
  }
}