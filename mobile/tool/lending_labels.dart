import 'dart:convert';
import 'dart:io';
import 'package:app/lending/labels.dart';
import 'package:app/lending/core.dart';
import 'package:app/lending/demo.dart';

/// Run in mobile with 'dart run tool/lending_labels.dart /tmp/rescue27-labels'.
Future<void> main(List<String> args) async {
  final dir = Directory(args.single)..createSync(recursive: true);
  final n = PracticeNetwork();
  Future<Json> save() =>
      n.callAs('A', {'action': 'save', 'name': 'Akkuschrauber'});
  final a = await save(), b = await save();
  final regular = File(
    'assets/fonts/Manrope-Regular.ttf',
  ).readAsBytesSync().buffer.asByteData();
  final bold = File(
    'assets/fonts/Manrope-Bold.ttf',
  ).readAsBytesSync().buffer.asByteData();
  Future<void> render(String name, List<Json> labels) async {
    final bytes = await labelPdf(
      ownerId: 'A',
      items: labels,
      regular: regular,
      bold: bold,
    );
    await File('${dir.path}/$name.pdf').writeAsBytes(bytes);
    await File('${dir.path}/$name.json').writeAsString(
      jsonEncode({for (final row in labels) deviceTag(row['code']): row['id']}),
    );
    for (final item in labels) {
      final scan = await n.callAs('B', {
        'action': 'scan',
        'code': item['code'],
      });
      if (scan['id'] != item['id']) throw StateError('Falsches Gerät');
    }
  }

  await render('Etiketten', [a, b]);
  await render('Nachdruck', [a, b]);
  final replacement = await n.callAs('A', {
    'action': 'replaceCode',
    'id': a['id'],
  });
  await render('Ersetzt', [replacement, b]);
  try {
    await n.callAs('B', {'action': 'scan', 'code': a['code']});
    throw StateError('Alter Code noch gültig');
  } on LoanError {
    stdout.writeln('Altes Etikett ungültig, neue Zuordnung geprüft.');
  }
}
