import 'package:flick/trailers.dart';
import 'package:flick/screens/windows_trailer.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Windows and Android TV support previews, iOS retains the external trailer link', () {
    try {
      for (final platform in [TargetPlatform.android, TargetPlatform.windows]) {
        debugDefaultTargetPlatformOverride = platform;
        expect(trailerPreviews, isTrue);
      }
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      expect(trailerPreviews, isFalse);
    } finally { debugDefaultTargetPlatformOverride = null; }
  });

  test('the Windows preview uses muted playback and quotes addon text safely', () {
    final html = windowsTrailerHtml((source: 'https://example.test/</script><script>alert(1)</script>.mp4', youtube: false), '#080808');
    expect(html, contains(r'\u003c/script>'));
    expect(html, isNot(contains('</script><script>alert')));
    expect(html, contains('player.muted=true'));
    expect(html, contains("window.chrome.webview.postMessage(e)"));
    final youtube = windowsTrailerHtml((source: 'P6AaSMfXHbA', youtube: true), '#080808');
    expect(youtube, contains("origin:'https://dev.local.flick'"));
    expect(youtube, contains('e.target.mute()'));
  });
  test('validates and deduplicates trailer references without arbitrary protocols', () {
    expect(parseTrailers(null), isEmpty);
    expect(parseTrailers([
      {'source': 'P6AaSMfXHbA', 'type': 'Trailer'},
      {'ytId': 'P6AaSMfXHbA'},
      {'source': 'P6AaSMfXHbA', 'type': 'Clip'},
      {'source': '<script>'},
      {'url': 'javascript:alert(1)'},
      {'url': 'file:///video.mp4'},
      {'url': 'https://user:secret@example.test/trailer.mp4'},
      {'url': 'https://example.test/trailer.mp4'},
      123,
    ]), [(source: 'P6AaSMfXHbA', youtube: true), (source: 'https://example.test/trailer.mp4', youtube: false)]);
    expect(trailerLink((source: 'P6AaSMfXHbA', youtube: true)), 'https://www.youtube.com/watch?v=P6AaSMfXHbA');
  });
}
