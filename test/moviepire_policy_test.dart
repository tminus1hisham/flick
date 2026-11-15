import 'package:flick/moviepire_policy.dart';
import 'package:flick/live/hls_proxy.dart' show fctvMediaAddresses;
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('fulfilled gzip responses describe decoded bytes and preserve verification cookies', () {
    expect(moviepireResponseHeaders({
      'content-encoding': ['gzip'], 'content-length': ['48'], 'transfer-encoding': ['chunked'],
      'content-type': ['application/json'], 'set-cookie': ['a=one; Secure', 'b=two; Secure'],
    }, decompressed: true), [
      {'name': 'content-type', 'value': 'application/json'},
      {'name': 'set-cookie', 'value': 'a=one; Secure'},
      {'name': 'set-cookie', 'value': 'b=two; Secure'},
    ]);
  });
  test('provider documents stay on known pages; Cloudflare is a child frame only', () {
    for (final host in ['screenfetch4.cyou', 'stellarconductornexus.com']) {
      expect(moviepireRequest('https://$host/embed/movie?tmdb=1', document: true, mainFrame: true), MoviepireRequest.page);
    }
    expect(moviepireRequest('https://challenges.cloudflare.com/cdn-cgi', document: true), MoviepireRequest.page);
    expect(moviepireRequest('https://challenges.cloudflare.com/cdn-cgi', document: true, mainFrame: true), MoviepireRequest.blocked);
    expect(moviepireRequest('https://ad.example/pl/anything/master.m3u8', document: true), MoviepireRequest.blocked);
  });

  test('only exact TLS token and playlist paths reach the checked native transport', () {
    expect(moviepireRequest('https://cdn.example/generate.php', document: false), MoviepireRequest.token);
    expect(moviepireRequest('https://cdn.example/pl/id/master.m3u8?token=x', document: false), MoviepireRequest.media);
    for (final url in ['http://cdn.example/generate.php', 'https://user:pass@cdn.example/generate.php',
      'https://cdn.example:444/generate.php', 'file:///generate.php', 'https://cdn.example/generate.php#x',
      'https://cdn.example/ad.js', 'https://cdn.example/anything.m3u8']) {
      expect(moviepireRequest(url, document: false), MoviepireRequest.blocked, reason: url);
    }
  });

  test('dynamic CDN requests cannot reach private IPs', () async {
    for (final host in ['127.0.0.1', '10.0.0.1', '192.168.1.1', '[::1]', '169.254.169.254']) {
      await expectLater(fctvMediaAddresses('https://$host/generate.php'), throwsArgumentError);
    }
  });
}
