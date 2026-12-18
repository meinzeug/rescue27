import 'dart:convert';
import 'dart:math';

typedef Json = Map<String, dynamic>;
typedef LoanGateway = Future<Json> Function(Json payload);

Json mapOf(Object? data) => data is Map ? Json.from(data) : {};
List<Json> rows(Object? data) => data is List ? data.map(mapOf).toList() : [];
Json copyMap(Json source) => jsonDecode(jsonEncode(source)) as Json;

class LoanError implements Exception {
  const LoanError(this.message);
  final String message;
  @override
  String toString() => message;
}

Never fail([String message = 'Dieses Gerät ist für dich nicht verfügbar.']) =>
    throw LoanError(message);

final _entropy = Random.secure();
String randomRef() =>
    base64UrlEncode(List.generate(24, (_) => _entropy.nextInt(256)));
String randomInvite() {
  const alphabet = '23456789ABCDEFGHJKLMNPQRSTUVWXYZ';
  return List.generate(
    10,
    (_) => alphabet[_entropy.nextInt(alphabet.length)],
  ).join();
}

String operationId() {
  final b = List.generate(16, (_) => _entropy.nextInt(256));
  b[6] = 0x40 | (b[6] & 15);
  b[8] = 0x80 | (b[8] & 63);
  String group(int a, int z) =>
      b.sublist(a, z).map((v) => v.toRadixString(16).padLeft(2, '0')).join();
  return [
    group(0, 4),
    group(4, 6),
    group(6, 8),
    group(8, 10),
    group(10, 16),
  ].join('-');
}

const inviteDomain = String.fromEnvironment(
  'INVITE_DOMAIN',
  defaultValue: 'friendshare.org',
);
const inviteDomainVerified = bool.fromEnvironment('INVITE_DOMAIN_VERIFIED');
String deviceTag(String raw) => 'R27:D:$raw';
String inviteTag(String raw) => 'R27:I:$raw';
String invitationText(String code, {required bool demo}) =>
    !demo && inviteDomainVerified
    ? 'Verbinde dich mit mir in RESCUE27. https://$inviteDomain/invite/$code'
    : 'Mein RESCUE27-Freundescode ist $code. Öffne Freunde und gib den Code ein.';

enum FriendInviteChannel { email, whatsapp, telegram }

const _rescueHome = 'https://rescue.dorfspy.de/';

Uri friendInviteUri(FriendInviteChannel channel, String code) {
  if (_invite(code) != code) throw ArgumentError('Ungültiger Freundescode');
  final text = invitationText(code, demo: false);
  final body = inviteDomainVerified ? text : '$text\n\n$_rescueHome';
  return switch (channel) {
    FriendInviteChannel.email => Uri(
      scheme: 'mailto',
      query:
          'subject=${Uri.encodeComponent('Einladung zu RESCUE27')}&body=${Uri.encodeComponent(body)}',
    ),
    FriendInviteChannel.whatsapp => Uri.https('wa.me', '/', {'text': body}),
    FriendInviteChannel.telegram => Uri(
      scheme: 'tg',
      host: 'msg_url',
      query:
          'url=${Uri.encodeComponent(inviteDomainVerified ? 'https://$inviteDomain/invite/$code' : _rescueHome)}'
          '&text=${Uri.encodeComponent(inviteDomainVerified ? 'Verbinde dich mit mir in RESCUE27.' : text)}',
    ),
  };
}

String? parseInvite(String raw) {
  final cleaned = raw.trim();
  final link = Uri.tryParse(cleaned);
  if (inviteDomainVerified &&
      link != null &&
      link.scheme == 'https' &&
      link.authority == inviteDomain &&
      link.pathSegments.length == 2 &&
      link.pathSegments.first == 'invite' &&
      !link.hasQuery &&
      !link.hasFragment) {
    return _invite(link.pathSegments.last);
  }
  return _invite(cleaned.startsWith('R27:I:') ? cleaned.substring(6) : cleaned);
}

String? _invite(String code) {
  final value = code.toUpperCase().replaceAll(RegExp(r'[ -]'), '');
  return RegExp(r'^[2-9A-HJ-NP-Z]{10}$').hasMatch(value) ? value : null;
}

String? parseDevice(String raw) =>
    RegExp(r'^R27:D:([a-zA-Z0-9_-]{32})$').firstMatch(raw.trim())?.group(1);

String normalize(String text) => text
    .toLowerCase()
    .trim()
    .replaceAll('ä', 'ae')
    .replaceAll('ö', 'oe')
    .replaceAll('ü', 'ue')
    .replaceAll('ß', 'ss')
    .replaceAll(RegExp(r'[^a-z0-9]'), '');
// Keep the cached and demo search aligned with backend/functions/catalog.js.
bool matches(Json item, String query) {
  String words(String value) => value
      .toLowerCase()
      .replaceAll('ä', 'a')
      .replaceAll('ö', 'o')
      .replaceAll('ü', 'u')
      .replaceAll('ß', 'ss')
      .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
      .trim();
  final searchable = words(
    [
      'name',
      'number',
      'category',
      'note',
    ].map((key) => item[key] ?? '').join(' '),
  );
  const equivalents = [
    ['winkelschleifer', 'flex', 'trennschleifer'],
    ['akkuschrauber', 'bohrschrauber', 'akkubohrer'],
    ['bohrhammer', 'schlagbohrer', 'schlagbohrmaschine'],
    ['heckenschere', 'strauchschere'],
    ['powerbank', 'zusatzakku', 'solarakku'],
    ['gartenschere', 'rosenschere'],
    ['hochdruckreiniger', 'karcher'],
  ];
  return words(query).split(' ').every((word) {
    final group = equivalents.where((g) => g.contains(word)).firstOrNull;
    return (group ?? [word]).any(searchable.contains);
  });
}

String loanQuestion(Json item) {
  final name = item['name'] as String;
  if (normalize(name).contains('winkelschleifer')) {
    return 'Kann ich mir deine Flex ausleihen?';
  }
  return 'Kann ich mir „$name“ ausleihen?';
}

String shortTime(int ms) {
  final t = DateTime.fromMillisecondsSinceEpoch(ms);
  String f(int n) => n.toString().padLeft(2, '0');
  return '${f(t.day)}.${f(t.month)}. ${f(t.hour)}:${f(t.minute)}';
}
