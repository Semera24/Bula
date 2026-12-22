/// Small HTTP helpers for the cloud server (plain `dart:io`).
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

class HttpError implements Exception {
  const HttpError(this.status, this.message);
  final int status;
  final String message;
}

/// Content-Security-Policy for every HTML page: nothing from elsewhere, no
/// scripts at all, forms only to this site, never inside a frame.
const htmlCsp =
    "default-src 'none'; style-src 'unsafe-inline'; img-src 'self' data:; "
    "form-action 'self'; frame-ancestors 'none'; base-uri 'none'";

Future<Uint8List> readBody(HttpRequest req, int limit) async {
  if (req.contentLength > limit) {
    throw const HttpError(413, 'Request too large.');
  }
  final bytes = BytesBuilder(copy: false);
  await for (final chunk in req) {
    bytes.add(chunk);
    if (bytes.length > limit) throw const HttpError(413, 'Request too large.');
  }
  return bytes.takeBytes();
}

/// Unpacks a gzip body, refusing more than [limit] bytes unpacked (so a
/// small upload cannot expand into gigabytes).
Future<Uint8List> gunzipCapped(List<int> gz, int limit) async {
  final out = BytesBuilder(copy: false);
  try {
    await for (final chunk in Stream.value(gz).transform(gzip.decoder)) {
      out.add(chunk);
      if (out.length > limit) {
        throw const HttpError(413, 'Request too large when unpacked.');
      }
    }
  } on FormatException {
    throw const HttpError(400, 'The body is not valid gzip.');
  }
  return out.takeBytes();
}

/// Browsers cannot send a cross-site JSON POST without asking first
/// (CORS), so requiring JSON also stops form-based request forgery.
void requireJson(HttpRequest req) {
  if (req.headers.contentType?.mimeType != 'application/json') {
    throw const HttpError(415, 'Send JSON.');
  }
}

Future<Map<String, Object?>> readJson(
  HttpRequest req,
  int limit, {
  bool allowGzip = false,
}) async {
  requireJson(req);
  final encoding = req.headers.value(HttpHeaders.contentEncodingHeader);
  var bytes = await readBody(req, limit);
  if (encoding != null && encoding != 'identity') {
    if (!allowGzip || encoding != 'gzip') {
      throw const HttpError(415, 'Unsupported Content-Encoding.');
    }
    bytes = await gunzipCapped(bytes, limit);
  }
  try {
    final v = jsonDecode(utf8.decode(bytes));
    if (v is Map<String, Object?>) return v;
  } on FormatException {
    // below
  }
  throw const HttpError(400, 'The body is not a JSON object.');
}

/// An HTML form post (`application/x-www-form-urlencoded`).
Future<Map<String, String>> readForm(HttpRequest req, int limit) async {
  if (req.headers.contentType?.mimeType !=
      'application/x-www-form-urlencoded') {
    throw const HttpError(415, 'Send the form.');
  }
  final bytes = await readBody(req, limit);
  try {
    return Uri.splitQueryString(utf8.decode(bytes));
  } on FormatException {
    throw const HttpError(400, 'The form could not be read.');
  }
}

Future<void> sendJson(HttpResponse res, int status, Object body) async {
  res
    ..statusCode = status
    ..headers.contentType = ContentType.json
    ..write(jsonEncode(body));
  await res.close();
}

Future<void> sendHtml(HttpResponse res, int status, String html) async {
  res
    ..statusCode = status
    ..headers.contentType = ContentType.html
    ..headers.set('Content-Security-Policy', htmlCsp)
    ..write(html);
  await res.close();
}

/// After a form post: 303 so a reload does not post again.
Future<void> redirect(HttpResponse res, String location) async {
  res
    ..statusCode = HttpStatus.seeOther
    ..headers.set(HttpHeaders.locationHeader, location);
  await res.close();
}

String? cookieValue(HttpRequest req, String name) {
  for (final c in req.cookies) {
    if (c.name == name && c.value.isNotEmpty) return c.value;
  }
  return null;
}

Cookie sessionCookie(
  String name,
  String value, {
  required bool secure,
  required String path,
  required Duration maxAge,
}) => Cookie(name, value)
  ..httpOnly = true
  ..secure = secure
  ..sameSite = SameSite.strict
  ..path = path
  ..maxAge = maxAge.inSeconds;

/// At most [limit] events per [window] per key. In memory only.
class RateLimiter {
  RateLimiter(this.limit, this.window, this.clock);
  final int limit;
  final Duration window;
  final DateTime Function() clock;
  final _seen = <String, List<DateTime>>{};

  bool allow(String key) {
    final now = clock();
    final list = _seen.putIfAbsent(key, () => [])
      ..removeWhere((t) => now.difference(t).abs() > window);
    if (_seen.length > 10000) _seen.removeWhere((_, v) => v.isEmpty);
    if (list.length >= limit) return false;
    list.add(now);
    return true;
  }
}

/// The client's address. Behind Caddy ([trustProxy]) every request comes
/// from the proxy, so the last `X-Forwarded-For` entry (the one Caddy
/// added) is used instead; never the first, which the client can forge.
String clientAddress(HttpRequest req, {bool trustProxy = false}) => addressFrom(
  req.headers['x-forwarded-for'],
  req.connectionInfo?.remoteAddress.address ?? '?',
  trustProxy: trustProxy,
);

/// [clientAddress] without the request: the connection's [remote], or
/// behind the proxy the last entry of the `X-Forwarded-For` lines [xff].
String addressFrom(
  List<String>? xff,
  String remote, {
  bool trustProxy = false,
}) {
  if (trustProxy && xff != null && xff.isNotEmpty) {
    final last = xff.last.split(',').last.trim();
    if (last.isNotEmpty && last.length < 64) return last;
  }
  return remote;
}

/// HTML-escapes text for element content and quoted attributes: `&`, `<`,
/// `>`, `"` and `'`. Slashes stay as they are, so links read normally.
String esc(Object? v) => const HtmlEscape(_escapeMode).convert('${v ?? ''}');

const _escapeMode = HtmlEscapeMode(
  name: 'bula',
  escapeLtGt: true,
  escapeQuot: true,
  escapeApos: true,
);
