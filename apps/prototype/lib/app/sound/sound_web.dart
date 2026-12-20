import 'dart:js_interop';

import '../alert_sound.dart' show Spoken;

@JS('Audio')
extension type _Audio._(JSObject _) implements JSObject {
  external factory _Audio(String src);
  external JSPromise<JSAny?> play();
  external set onended(JSFunction? f);
}

@JS('SpeechSynthesisUtterance')
extension type _Utterance._(JSObject _) implements JSObject {
  external factory _Utterance(String text);
  external set lang(String v);
  external set rate(num v);
}

extension type _Voice._(JSObject _) implements JSObject {
  external String get lang;
}

@JS('speechSynthesis')
external _Synth? get _synth;

extension type _Synth._(JSObject _) implements JSObject {
  external void speak(_Utterance u);
  external JSArray<_Voice> getVoices();
}

/// Web: an HTML audio element, then the browser's speech voice. Browsers
/// allow both after the first tap on the page, which staff always make
/// before an alert can arrive.
Future<void> announce(String asset, Spoken? say) async {
  // Flutter web serves bundled assets under assets/<asset path>.
  final audio = _Audio('assets/$asset');
  if (say != null) {
    audio.onended = (() => _speak(say)).toJS;
  }
  await audio.play().toDart;
}

void _speak(Spoken say) {
  final synth = _synth;
  if (synth == null) return;
  final hasVoice = synth.getVoices().toDart.any(
    (v) => v.lang.toLowerCase().startsWith(say.lang),
  );
  final useOwn = say.lang == 'en' || hasVoice;
  final u = _Utterance(useOwn ? say.text : say.english)
    ..lang = useOwn && say.lang == 'am' ? 'am-ET' : 'en-US'
    ..rate = 0.95;
  synth.speak(u);
}
