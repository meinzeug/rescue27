import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:url_launcher/url_launcher.dart';
import '../cloud.dart' show Gateway, JsonMap;

/// Validate locally before making a product lookup. A leading zero is part of
/// the identifier. A check digit cannot establish the identity of the product.
String? pantryGtin(String input) {
  final code = input.replaceAll(RegExp(r'[\s-]'), '');
  if (!const {8, 12, 13, 14}.contains(code.length) ||
      !RegExp(r'^\d+$').hasMatch(code) ||
      RegExp(r'^0+$').hasMatch(code)) {
    return null;
  }
  var sum = 0;
  for (int i = code.length - 1, weight = 1; i >= 0; i--, weight = 4 - weight) {
    sum += (code.codeUnitAt(i) - 48) * weight;
  }
  return sum % 10 == 0 ? code : null;
}

Future<Map<String, dynamic>?> scanPantryCode(
  BuildContext context,
  Gateway gateway, {
  Future<String?> Function(BuildContext)? camera,
}) => Navigator.push<JsonMap>(
  context,
  MaterialPageRoute(builder: (_) => _Lookup(gateway, camera)),
);

const _pine = Color(0xff173f32), _muted = Color(0xff50665e);
const _small = TextStyle(color: _muted, height: 1.45, fontSize: 13);

class _Lookup extends StatefulWidget {
  const _Lookup(this.gateway, this.camera);
  final Gateway gateway;
  final Future<String?> Function(BuildContext)? camera;
  @override
  State<_Lookup> createState() => _LookupState();
}

class _LookupState extends State<_Lookup> {
  final text = TextEditingController();
  String? invalid, note;
  bool loading = false;
  JsonMap? response;

  @override
  void dispose() {
    text.dispose();
    super.dispose();
  }

  Future<void> _scan() async {
    FocusScope.of(context).unfocus();
    final camera = widget.camera;
    if (camera == null && !Platform.isAndroid && !Platform.isIOS) {
      setState(
        () => note =
            'Kamera nicht verfügbar. Gib die Nummer unter dem Strichcode ein.',
      );
      return;
    }
    final value = camera != null
        ? await camera(context)
        : await Navigator.push<String>(
            context,
            MaterialPageRoute(builder: (_) => const _Camera()),
          );
    if (!mounted || value == null) return;
    setState(() {
      text.text = value;
      invalid = null;
      note = value.isEmpty ? 'Gib die Nummer unter dem Strichcode ein.' : null;
      response = null;
    });
    if (value.isNotEmpty) await _search(fromCamera: true);
  }

  Future<void> _search({bool fromCamera = false}) async {
    if (loading) return;
    final code = pantryGtin(text.text);
    FocusScope.of(context).unfocus();
    if (code == null) {
      setState(() {
        response = null;
        invalid =
            'Prüfe die Nummer und die letzte Ziffer. Erlaubt sind 8, 12, 13 oder 14 Ziffern.';
        note = null;
      });
      return;
    }
    setState(() {
      loading = true;
      text.text = code;
      note = null;
      invalid = null;
      response = null;
    });
    try {
      final result = await widget
          .gateway({'action': 'productLookup', 'barcode': code})
          .timeout(const Duration(seconds: 15));
      if (!mounted) return;
      if (result['barcode'] != code || result['found'] is! bool) {
        throw const FormatException();
      }
      if (result['found'] == true) {
        if (fromCamera) {
          Navigator.pop(context, result);
          return;
        }
        response = result;
      } else {
        response = {'found': false, 'barcode': code};
        note =
            'Kein Treffer für diese Nummer. Du kannst den Artikel selbst eintragen.';
      }
    } catch (_) {
      if (!mounted) return;
      response = {'found': false, 'barcode': code};
      note =
          'Produktsuche nicht erreichbar. Versuche es später erneut oder trage den Artikel selbst ein.';
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> _open(Uri url) async {
    try {
      if (await launchUrl(url, mode: LaunchMode.externalApplication)) return;
    } catch (_) {}
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Link konnte nicht geöffnet werden.')),
      );
    }
  }

  static const _sites = {
    'world.openfoodfacts.org': 'Open Food Facts',
    'world.openbeautyfacts.org': 'Open Beauty Facts',
    'world.openproductsfacts.org': 'Open Products Facts',
    'world.openpetfoodfacts.org': 'Open Pet Food Facts',
  };
  String get sourceHost {
    final candidate = Uri.tryParse(response?['url']?.toString() ?? '');
    if (candidate != null &&
        candidate.scheme == 'https' &&
        _sites.containsKey(candidate.host)) {
      return candidate.host;
    }
    return 'world.openfoodfacts.org';
  }

  String get sourceName => _sites[sourceHost]!;
  Widget _details(JsonMap item) {
    String value(String field) {
      final v = item[field];
      return v is String
          ? v.trim()
          : v is num
          ? v.toString().replaceAll('.', ',')
          : '';
    }

    final name = value('name'), brand = value('brand'), kcal = value('kcal100');
    final quantity = [
      value('quantity'),
      value('unit'),
    ].where((s) => s.isNotEmpty).join(' ');
    final code = item['barcode'] as String;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xffdce6df)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            name.isEmpty ? 'Produkt ohne Namen' : name,
            style: const TextStyle(
              fontWeight: FontWeight.w800,
              color: _pine,
              fontSize: 21,
            ),
          ),
          if (brand.isNotEmpty) Text(brand, style: _small),
          const SizedBox(height: 10),
          Text(
            quantity.isEmpty ? 'Packungsgröße fehlt' : 'Packung · $quantity',
          ),
          if (kcal.isNotEmpty) Text('$kcal kcal je 100 g bzw. 100 ml'),
          const SizedBox(height: 8),
          const Text(
            'Bitte mit der Verpackung vergleichen. Angaben können fehlen oder veraltet sein.',
            style: _small,
          ),
          TextButton(
            onPressed: () => _open(Uri.https(sourceHost, '/product/$code')),
            child: Text('Produkt bei $sourceName'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, item),
            child: const Text('Angaben übernehmen'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Barcode')),
    body: SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 30),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Produkt erkennen',
                  style: TextStyle(
                    color: _pine,
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Nach dem Scan sucht Dorfspy die Nummer automatisch bei Open Food Facts. Das Kamerabild bleibt auf dem Handy. Du kannst die Nummer auch eintippen.',
                  style: _small,
                ),
                const SizedBox(height: 16),
                OutlinedButton.icon(
                  onPressed: loading ? null : _scan,
                  icon: const Icon(Icons.document_scanner_outlined),
                  label: const Text('Mit Kamera scannen'),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: text,
                  enabled: !loading,
                  keyboardType: TextInputType.number,
                  maxLength: 32,
                  autocorrect: false,
                  enableSuggestions: false,
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    labelText: 'Strichcode-Nummer',
                    hintText: 'EAN, UPC oder GTIN',
                    counterText: '',
                    errorText: invalid,
                    errorMaxLines: 5,
                  ),
                  onSubmitted: (_) => _search(),
                  onChanged: (_) => setState(() {
                    invalid = null;
                    note = null;
                    response = null;
                  }),
                ),
                const SizedBox(height: 12),
                if (response?['found'] != true)
                  FilledButton.icon(
                    onPressed: loading ? null : _search,
                    icon: const Icon(Icons.search),
                    label: Text(loading ? 'Suche läuft …' : 'Produkt suchen'),
                  ),
                if (loading) const LinearProgressIndicator(),
                if (note != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(note!, style: _small),
                  ),
                if (response?['found'] == true) _details(response!),
                if (!loading)
                  TextButton(
                    onPressed: () {
                      final code = pantryGtin(text.text);
                      Navigator.pop(
                        context,
                        code == null
                            ? null
                            : <String, dynamic>{
                                'found': false,
                                'barcode': code,
                              },
                      );
                    },
                    child: Text(
                      pantryGtin(text.text) == null
                          ? 'Zurück zum Vorrat'
                          : 'Artikel selbst eintragen',
                    ),
                  ),
                const Divider(height: 26),
                Text(
                  'Produktdaten © $sourceName und Mitwirkende. Datenbank unter der Open Database License (ODbL) 1.0.',
                  style: _small,
                ),
                Wrap(
                  spacing: 8,
                  children: [
                    TextButton(
                      onPressed: () => _open(Uri.https(sourceHost, '/data')),
                      child: const Text('Datenquelle'),
                    ),
                    TextButton(
                      onPressed: () => _open(
                        Uri.https('opendatacommons.org', '/licenses/odbl/1-0/'),
                      ),
                      child: const Text('Lizenz'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class _Camera extends StatefulWidget {
  const _Camera();
  @override
  State<_Camera> createState() => _CameraState();
}

class _CameraState extends State<_Camera> {
  bool done = false;
  String? warning;
  void _detected(BarcodeCapture capture) {
    if (done || !mounted || ModalRoute.of(context)?.isCurrent != true) return;
    for (final item in capture.barcodes) {
      if (!const {
        BarcodeFormat.ean8,
        BarcodeFormat.ean13,
        BarcodeFormat.upcA,
        BarcodeFormat.itf14,
      }.contains(item.format)) {
        continue;
      }
      final code = pantryGtin(item.rawValue ?? '');
      if (code == null) continue;
      done = true;
      Navigator.pop(context, code);
      return;
    }
    if (warning == null) {
      setState(
        () => warning =
            'Kein gültiger Produktcode erkannt. Scanne den Strichcode erneut oder tippe die Nummer ein.',
      );
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Scannen')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text('Halte den Strichcode vollständig ins Bild.'),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: SizedBox(
              height: 240,
              child: MobileScanner(
                onDetect: _detected,
                errorBuilder: (_, _) => const ColoredBox(
                  color: Color(0xffe6f3eb),
                  child: Center(
                    child: SingleChildScrollView(
                      padding: EdgeInsets.all(16),
                      child: Text(
                        'Kamera nicht verfügbar oder nicht freigegeben. Du kannst die Nummer eintippen.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (warning != null) Text(warning!, style: _small),
          const SizedBox(height: 16),
          FilledButton.tonal(
            onPressed: () {
              done = true;
              Navigator.pop(context, '');
            },
            child: const Text('Nummer eintippen'),
          ),
        ],
      ),
    ),
  );
}
