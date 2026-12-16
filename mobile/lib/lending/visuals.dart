part of 'lending.dart';

const _forest = Color(0xff173f32),
    _muted = Color(0xff55685f),
    _mist = Color(0xffe6efe7),
    _cream = Color(0xfff7f8f3),
    _orange = Color(0xffec7538),
    _line = Color(0xffdee5de);
const _strong = TextStyle(
  fontSize: 17,
  fontWeight: FontWeight.w700,
  color: _forest,
  height: 1.28,
);
const _body = TextStyle(fontSize: 14, color: _muted, height: 1.45);
const _small = TextStyle(fontSize: 12.5, color: _muted, height: 1.4);
const _gap = SizedBox(height: 12), _largeGap = SizedBox(height: 22);
const _inset = EdgeInsets.fromLTRB(19, 12, 19, 32);
const _large = TextStyle(
  fontSize: 29,
  height: 1.15,
  letterSpacing: -1.1,
  fontWeight: FontWeight.w800,
  color: _forest,
);
const _softOrange = Color(0xffffeadb);
const _burnt = Color(0xff8a3919);

String _reach(int i) => switch (i) {
  0 => 'Nur ich',
  1 => 'Nur Freunde',
  _ => 'Bis Grad $i',
};

class _Mark extends CustomPainter {
  const _Mark();
  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 40);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(0, 0, 40, 40),
        const Radius.circular(12),
      ),
      Paint()..color = _forest,
    );
    final edge = Paint()
      ..color = _cream
      ..strokeWidth = 1.8
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(
      Path()
        ..moveTo(8, 25)
        ..lineTo(8, 14)
        ..lineTo(20, 7)
        ..lineTo(32, 14)
        ..lineTo(32, 25)
        ..lineTo(20, 32)
        ..close(),
      edge,
    );
    canvas.drawPath(
      Path()
        ..moveTo(13, 26)
        ..lineTo(20, 11)
        ..lineTo(27, 26)
        ..lineTo(20, 23)
        ..close(),
      Paint()..color = _cream,
    );
    final accent = Paint()..color = const Color(0xffff985b);
    canvas.drawPath(
      Path()
        ..moveTo(20, 11)
        ..lineTo(27, 26)
        ..lineTo(20, 23)
        ..close(),
      accent,
    );
    canvas.drawCircle(const Offset(20, 27), 1.2, accent);
  }

  @override
  bool shouldRepaint(_Mark oldDelegate) => false;
}

/// Simple, self-contained product illustrations for devices without a photo.
class _EquipmentArt extends CustomPainter {
  const _EquipmentArt(this.kind);
  final String kind;
  @override
  void paint(Canvas c, Size size) {
    c.scale(size.width / 100);
    const ink = Color(0xff173f32),
        metal = Color(0xff78918d),
        cream = Color(0xfff5f2e3),
        yellow = Color(0xfff9be55);
    final paint = Paint()..isAntiAlias = true;
    void box(double x, double y, double w, double h, double r, Color color) {
      c.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(x, y, w, h), Radius.circular(r)),
        paint..color = color,
      );
    }

    void disc(double x, double y, double radius, Color color) =>
        c.drawCircle(Offset(x, y), radius, paint..color = color);
    void line(
      double x,
      double y,
      double endX,
      double endY,
      double weight,
      Color color,
    ) {
      c.drawLine(
        Offset(x, y),
        Offset(endX, endY),
        Paint()
          ..strokeWidth = weight
          ..strokeCap = StrokeCap.round
          ..color = color,
      );
    }

    c.drawOval(
      const Rect.fromLTWH(16, 77, 68, 6),
      paint..color = const Color(0x16133f32),
    );
    switch (kind) {
      case 'grinder':
        c.translate(47, 51);
        c.rotate(-.43);
        box(-18, -10, 52, 21, 6, ink);
        box(-9, -12, 34, 24, 7, _orange);
        box(21, -9, 16, 18, 4, ink);
        box(-21, -10, 12, 21, 4, metal);
        box(-17, 5, 7, 23, 3, ink);
        box(-20, 11, 13, 16, 3, ink);
        for (final x in [9.0, 13.0, 17.0]) {
          line(x, -5, x, 0, 1.8, ink);
        }
        disc(-23, -2, 18, ink);
        disc(-23, -2, 14, metal);
        disc(-23, -2, 9, cream);
        disc(-23, -2, 5, ink);
        line(-6, 4, 2, 4, 2, cream);
      case 'drill':
        c.translate(48, 50);
        c.rotate(-.13);
        box(1, -14, 17, 40, 4, ink);
        box(-3, 19, 30, 11, 3, ink);
        box(-3, 19, 30, 5, 2, yellow);
        box(-6, -9, 10, 10, 3, _orange);
        box(-19, -24, 50, 24, 6, yellow);
        box(21, -23, 10, 22, 4, ink);
        box(-30, -20, 15, 16, 3, ink);
        box(-38, -17, 9, 10, 2, metal);
        box(-45, -14, 10, 4, 1, ink);
        box(-11, -25, 4, 26, 2, ink);
        for (final x in [7.0, 11.0, 15.0]) {
          line(x, -18, x, -13, 1.8, ink);
        }
        box(-2, -11, 11, 4, 1, cream);
        box(9, 1, 6, 14, 2, yellow);
      case 'ladder':
        line(39, 23, 21, 78, 6, ink);
        line(61, 23, 79, 78, 6, metal);
        line(62, 23, 44, 78, 6, ink);
        for (final n in [0.0, 1.0, 2.0, 3.0]) {
          line(35 - 4 * n, 35 + 11 * n, 59 - 4 * n, 35 + 11 * n, 5, metal);
        }
        box(33, 18, 35, 8, 2, _orange);
        box(16, 75, 10, 6, 1, _orange);
        box(39, 75, 10, 6, 1, _orange);
      case 'power':
        c.translate(50, 49);
        c.rotate(.22);
        box(-22, -31, 45, 65, 8, ink);
        box(-18, -27, 37, 48, 5, metal);
        for (var i = 0; i < 3; i++) {
          for (var j = 0; j < 4; j++) {
            box(-16 + 11.0 * i, -25 + 11.0 * j, 9, 9, 1, ink);
          }
        }
        for (var k = 0; k < 4; k++) {
          disc(-11 + 5.0 * k, 27, 1.6, k < 3 ? yellow : metal);
        }
        c.drawPath(
          Path()
            ..moveTo(5, -19)
            ..lineTo(-10, 1)
            ..lineTo(-2, 1)
            ..lineTo(-6, 13)
            ..lineTo(10, -6)
            ..lineTo(2, -6)
            ..close(),
          paint..color = yellow,
        );
      case 'lamp':
        c.drawOval(
          const Rect.fromLTWH(34, 12, 32, 31),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 4
            ..color = ink,
        );
        box(32, 31, 36, 37, 7, ink);
        box(36, 33, 28, 33, 5, yellow);
        box(40, 36, 8, 26, 4, cream);
        box(29, 25, 42, 10, 5, ink);
        box(29, 64, 42, 13, 4, ink);
        disc(50, 70, 3, _orange);
        for (final x in [18.0, 82.0]) {
          line(x, 40, x < 50 ? 23 : 77, 44, 3, _orange);
          line(x, 58, x < 50 ? 23 : 77, 55, 3, _orange);
        }
    }
  }

  @override
  bool shouldRepaint(_EquipmentArt oldDelegate) => oldDelegate.kind != kind;
}

class _DeviceArt extends StatelessWidget {
  const _DeviceArt(this.name, {this.photo, this.size = 67});
  final String name;
  final Uint8List? photo;
  final double size;
  @override
  Widget build(BuildContext context) {
    final n = normalize(name);
    final (type, background, icon) = switch (n) {
      _ when n.contains('schleifer') || n.contains('flex') => (
        'grinder',
        _softOrange,
        Icons.build_outlined,
      ),
      _ when n.contains('schrauber') || n.contains('bohrer') => (
        'drill',
        const Color(0xfff7efcf),
        Icons.build_outlined,
      ),
      _ when n.contains('leiter') => (
        'ladder',
        const Color(0xffe4edf0),
        Icons.stairs_outlined,
      ),
      _ when n.contains('powerbank') => (
        'power',
        _mist,
        Icons.battery_charging_full,
      ),
      _ when n.contains('laterne') || n.contains('lampe') => (
        'lamp',
        const Color(0xffffeed2),
        Icons.light_outlined,
      ),
      _ when n.contains('schere') => ('', _mist, Icons.content_cut),
      _ when n.contains('tasche') => ('', _softOrange, Icons.luggage_outlined),
      _ when n.contains('pumpe') => ('', _mist, Icons.pedal_bike_outlined),
      _ => ('', _mist, Icons.handyman_outlined),
    };
    return ClipRRect(
      borderRadius: BorderRadius.circular(size * .22),
      child: SizedBox.square(
        dimension: size,
        child: photo != null
            ? Image.memory(photo!, fit: BoxFit.cover)
            : ColoredBox(
                color: background,
                child: type != ''
                    ? CustomPaint(painter: _EquipmentArt(type))
                    : Icon(icon, size: size * .47, color: _forest),
              ),
      ),
    );
  }
}

class _Plate extends StatelessWidget {
  const _Plate(
    this.child, {
    this.tap,
    this.color = Colors.white,
    this.padding = 14,
  });
  final Widget child;
  final VoidCallback? tap;
  final Color color;
  final double padding;
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: color,
        shape: RoundedRectangleBorder(
          side: BorderSide(color: color == Colors.white ? _line : color),
          borderRadius: BorderRadius.circular(20),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: tap,
          child: Padding(padding: EdgeInsets.all(padding), child: child),
        ),
      ),
    );
  }
}

class _Status extends StatelessWidget {
  const _Status(this.item, this.uid);
  final Json item;
  final String uid;
  @override
  Widget build(BuildContext context) {
    final loan = item['loaned'] == true;
    final text = loan
        ? (item['borrowerId'] == uid ? 'Bei dir' : 'Verliehen')
        : (item['requested'] == true ? 'Angefragt' : 'Frei');
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: loan ? _softOrange : _mist,
        borderRadius: BorderRadius.circular(30),
      ),
      child: Text(
        text,
        style: _small.copyWith(
          fontWeight: FontWeight.w700,
          color: loan ? _burnt : _forest,
        ),
      ),
    );
  }
}

String _ownerLabel(Json d, LendingController c) => d['ownerId'] == c.uid
    ? 'Dein Gerät  ·  ${_reach(d['share'] ?? 0)}'
    : d['restricted'] == true
    ? 'Nur Rückgabe'
    : '${d['ownerName']}  ·  Grad ${d['degree']}';

class _DeviceRow extends StatelessWidget {
  const _DeviceRow(this.item, this.c, this.tap, {this.action});
  final Json item;
  final LendingController c;
  final VoidCallback tap;
  final Widget? action;
  @override
  Widget build(BuildContext context) {
    final mine = item['ownerId'] == c.uid;
    final label = mine && item['borrowerName'] != null
        ? 'Bei ${item['borrowerName']}'
        : _ownerLabel(item, c);
    return _Plate(
      padding: 12,
      tap: tap,
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (_, box) {
              final wrap =
                  box.maxWidth < 300 ||
                  MediaQuery.textScalerOf(context).scale(14) > 16;
              return Row(
                children: [
                  _DeviceArt(
                    item['name'],
                    photo: c.photo(item['id']),
                    size: wrap ? 48 : 64,
                  ),
                  const SizedBox(width: 13),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item['name'],
                          style: wrap
                              ? _strong.copyWith(fontSize: 16)
                              : _strong,
                        ),
                        const SizedBox(height: 4),
                        Text(label, style: _small),
                        if (wrap) ...[
                          const SizedBox(height: 6),
                          _Status(item, c.uid),
                        ],
                      ],
                    ),
                  ),
                  if (!wrap) ...[
                    const SizedBox(width: 6),
                    _Status(item, c.uid),
                  ],
                ],
              );
            },
          ),
          if (c.pending(item['id'])) ...[
            _gap,
            const Text(
              'Noch nicht abgeglichen',
              style: TextStyle(color: _burnt),
            ),
          ],
          if (item['manual'] == true && item['borrowerId'] == c.uid) ...[
            _gap,
            Text('Von ${item['ownerName']} eingetragen', style: _small),
          ],
          if (item['reported'] == true) ...[
            _gap,
            Text(
              mine
                  ? 'Verwechslung gemeldet. Bitte klären.'
                  : 'Verwechslung gemeldet',
              style: const TextStyle(color: _burnt),
            ),
          ],
          if (action != null) ...[_gap, action!],
        ],
      ),
    );
  }
}

Widget _section(String text) => Padding(
  padding: const EdgeInsets.only(top: 10, bottom: 12),
  child: Text(text, style: _strong.copyWith(fontSize: 19, letterSpacing: -.35)),
);
Widget _empty(
  IconData icon,
  String title,
  String subtitle, {
  List<Widget> buttons = const [],
}) => _Plate(
  color: _mist,
  padding: 22,
  Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Align(
        alignment: Alignment.centerLeft,
        child: Icon(icon, color: _forest, size: 34),
      ),
      _gap,
      Text(title, style: _strong),
      const SizedBox(height: 5),
      Text(subtitle, style: _body),
      if (buttons.isNotEmpty) ...[_largeGap, ...buttons],
    ],
  ),
);
void _toast(BuildContext context, String message, {SnackBarAction? action}) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message), action: action));
}

Future<T?> _protect<T>(BuildContext context, Future<T> Function() task) async {
  try {
    return await task();
  } catch (e) {
    if (context.mounted) _toast(context, describeFailure(e));
    return null;
  }
}

Future<bool> _confirm(
  BuildContext context,
  String title,
  String message,
  String positive,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(positive),
          ),
        ],
      ),
    ) ??
    false;
