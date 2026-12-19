import 'dart:js_interop';

@JS('Audio')
extension type _Audio._(JSObject _) implements JSObject {
  external factory _Audio(String src);
  external JSPromise<JSAny?> play();
}

/// Web: an HTML audio element. Browsers allow it after the first tap on the
/// page, which staff always make before an alert can arrive.
Future<void> playAsset(String asset) async {
  // Flutter web serves bundled assets under assets/<asset path>.
  await _Audio('assets/$asset').play().toDart;
}
