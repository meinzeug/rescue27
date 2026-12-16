part of 'lending.dart';

/// Decode and re-encode pixels, stripping EXIF (including GPS), ICC and text data.
Uint8List cleanDeviceImage(Uint8List bytes) {
  final decoded = im.decodeImage(bytes);
  if (decoded == null || decoded.width * decoded.height > 16000000) {
    fail('Dieses Foto kann nicht geladen werden.');
  }
  var pixels = im.bakeOrientation(decoded);
  if (pixels.width > 1280 || pixels.height > 1280) {
    pixels = pixels.width >= pixels.height
        ? im.copyResize(pixels, width: 1280)
        : im.copyResize(pixels, height: 1280);
  }
  pixels.exif = im.ExifData();
  pixels.iccProfile = null;
  pixels.textData = null;
  final jpg = im.encodeJpg(pixels, quality: 82);
  if (jpg.length > 2 * 1024 * 1024) fail('Bitte ein kleineres Foto wählen.');
  return jpg;
}

class _ScanPage extends StatefulWidget {
  const _ScanPage();
  @override
  State<_ScanPage> createState() => _ScanState();
}

class _ScanState extends State<_ScanPage> {
  bool done = false;
  String? error;
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _forest,
      appBar: AppBar(
        backgroundColor: _forest,
        foregroundColor: Colors.white,
        title: const Text('Code scannen'),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              flex: 3,
              child: MobileScanner(
                errorBuilder: (_, e) => Center(
                  child: SingleChildScrollView(
                    padding: _inset,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.no_photography_outlined,
                          color: Colors.white,
                          size: 50,
                        ),
                        _largeGap,
                        const Text(
                          'Kamera nicht verfügbar',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 21,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        _gap,
                        const Text(
                          'Suche nach der Gerätenummer oder gib einen Freundescode unter „Freunde“ ein.',
                          style: TextStyle(color: Colors.white),
                          textAlign: TextAlign.center,
                        ),
                        _largeGap,
                        FilledButton.tonal(
                          onPressed: () => Navigator.pop(context),
                          child: const Text('Zurück zur App'),
                        ),
                      ],
                    ),
                  ),
                ),
                onDetect: (capture) {
                  if (done || !mounted) return;
                  for (final barcode in capture.barcodes) {
                    final raw = barcode.rawValue?.trim() ?? '';
                    if (parseDevice(raw) != null ||
                        (raw.startsWith('R27:I:') ||
                                raw.startsWith('https://')) &&
                            parseInvite(raw) != null) {
                      done = true;
                      Navigator.pop(context, raw);
                      return;
                    }
                  }
                  if (error == null) {
                    setState(
                      () => error =
                          'Dieser Code gehört zu keinem Gerät und keiner Freundeseinladung von RESCUE27.',
                    );
                  }
                },
                overlayBuilder: (_, box) => Center(
                  child: Container(
                    width: box.biggest.shortestSide * .74,
                    height: box.biggest.shortestSide * .74,
                    decoration: BoxDecoration(
                      border: Border.all(width: 3, color: Colors.white),
                      borderRadius: BorderRadius.circular(26),
                    ),
                  ),
                ),
              ),
            ),
            Flexible(
              fit: FlexFit.loose,
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Text(
                  error ??
                      'Halte das Geräteetikett oder den Freundescode vor die Kamera.',
                  style: const TextStyle(color: Colors.white, fontSize: 16),
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> _showLabels(
  BuildContext context,
  LendingController c,
  List<Json> labels,
) async {
  final bytes = await _protect(
    context,
    () async => labelPdf(
      ownerId: c.uid,
      items: labels,
      regular: await rootBundle.load('assets/fonts/Manrope-Regular.ttf'),
      bold: await rootBundle.load('assets/fonts/Manrope-Bold.ttf'),
    ),
  );
  if (bytes == null || !context.mounted) return;
  await Navigator.push<void>(
    context,
    MaterialPageRoute(builder: (_) => _LabelPreview(bytes)),
  );
}

class _LabelPreview extends StatelessWidget {
  const _LabelPreview(this.bytes);
  final Uint8List bytes;
  @override
  Widget build(BuildContext context) {
    const fileName = 'RESCUE27-Etiketten.pdf';
    return Scaffold(
      appBar: AppBar(title: const Text('Etiketten · A4')),
      body: PdfPreview(
        build: (_) => bytes,
        useActions: false,
        canChangeOrientation: false,
        canDebug: false,
        initialPageFormat: PdfPageFormat.a4,
        canChangePageFormat: false,
        dynamicLayout: false,
        onError: (_, e) => const Center(
          child: Text(
            'Vorschau nicht verfügbar. Du kannst die PDF trotzdem exportieren.',
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Wrap(
            alignment: WrapAlignment.center,
            spacing: 10,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: () => _protect(
                  context,
                  () => Printing.sharePdf(
                    bytes: bytes,
                    filename: fileName,
                    bounds:
                        (context.findRenderObject() as RenderBox).localToGlobal(
                          Offset.zero,
                        ) &
                        context.size!,
                  ),
                ),
                icon: const Icon(Icons.ios_share_rounded),
                label: const Text('PDF exportieren'),
              ),
              FilledButton.icon(
                onPressed: () => _protect(
                  context,
                  () => Printing.layoutPdf(
                    onLayout: (_) => bytes,
                    format: PdfPageFormat.a4,
                    dynamicLayout: false,
                    name: fileName,
                  ),
                ),
                icon: const Icon(Icons.print_outlined),
                label: const Text('Drucken'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BatchLabels extends StatefulWidget {
  const _BatchLabels(this.c);
  final LendingController c;
  @override
  State<_BatchLabels> createState() => _BatchLabelsState();
}

class _BatchLabelsState extends State<_BatchLabels> {
  final chosen = <String>{};
  @override
  Widget build(BuildContext context) {
    final c = widget.c;
    return ListenableBuilder(
      listenable: c,
      builder: (_, child) {
        final items = c.own
            .where((d) => d['code'] != null && d['restricted'] != true)
            .toList();
        final selected = items.where((v) => chosen.contains(v['id'])).toList();
        return Scaffold(
          appBar: AppBar(title: const Text('Etiketten drucken')),
          body: ListView(
            padding: _inset,
            children: [
              const Text(
                'Wähle die Geräte für deinen A4-Bogen. Die Nummer unterscheidet gleichnamige Geräte.',
                style: _body,
              ),
              if (items.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 20),
                  child: Text(
                    'Noch keine Geräte mit druckbarem Etikett. Trage unter „Meine Geräte“ ein Gerät ein.',
                    style: _body,
                  ),
                )
              else
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: () => setState(() {
                      if (selected.length == items.length) {
                        chosen.clear();
                      } else {
                        chosen.addAll(items.map((e) => e['id'] as String));
                      }
                    }),
                    child: Text(
                      selected.length == items.length
                          ? 'Auswahl aufheben'
                          : 'Alle angezeigten auswählen',
                    ),
                  ),
                ),
              for (final item in items)
                _Plate(
                  padding: 2,
                  CheckboxListTile(
                    value: chosen.contains(item['id']),
                    onChanged: (v) => setState(() {
                      if (v == true) {
                        chosen.add(item['id']);
                      } else {
                        chosen.remove(item['id']);
                      }
                    }),
                    title: Text(item['name'], style: _strong),
                    subtitle: Text('Nr. ${item['number']}'),
                  ),
                ),
              if (c.moreMine != null)
                OutlinedButton(
                  onPressed: c.busy ? null : () => c.refresh(appendOwn: true),
                  child: const Text('Weitere Geräte laden'),
                ),
            ],
          ),
          bottomNavigationBar: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: FilledButton.icon(
                onPressed: selected.isEmpty
                    ? null
                    : () => _showLabels(context, c, selected),
                icon: const Icon(Icons.picture_as_pdf_outlined),
                label: Text('Vorschau · ${selected.length} ausgewählt'),
              ),
            ),
          ),
        );
      },
    );
  }
}
