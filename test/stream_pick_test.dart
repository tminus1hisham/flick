import 'package:flick/addons.dart';
import 'package:flick/stream_pick.dart';
import 'package:flutter_test/flutter_test.dart';

AddonStream _s(String quality, {int? seeds, String? size, String? url, String? hash, String extra = '', String? external}) => (
  name: 'Source\n$quality',
  title: 'Film $quality$extra\n${seeds == null ? '' : '👤 $seeds '}${size == null ? '' : '💾 $size'}',
  infoHash: url == null && external == null ? (hash ?? '$quality$seeds$size$extra') : null,
  fileIdx: null, url: url, externalUrl: external, trackers: const [], filename: null, headers: const {},
  subtitles: const [], videoSize: null, videoHash: null, bingeGroup: null,
);

List<String> _order(List<AddonStream> streams,
        {Duration? runtime, int? speed, bool metered = false, bool tv = false, bool foreignLast = true, String? maxQuality}) =>
    rankStreams(streams.map((s) => (stream: s, addon: null)),
        runtime: runtime, speed: speed, metered: metered, tv: tv, foreignLast: foreignLast, maxQuality: maxQuality)
      .map((c) => c.stream.name!.split('\n').last + (c.stream.infoHash == null ? ' direct' : ' s${describe(c.stream).seeders}')).toList();

void main() {
  group('parsers', () {
    test('sizes', () {
      expect(parseSize('1 KB'), 1024);
      expect(parseSize('1.5 GB'), (1.5 * (1 << 30)).round());
      expect(parseSize('859.37 MiB'), (859.37 * (1 << 20)).round());
      for (final bad in [null, '', 'big', '12']) { expect(parseSize(bad), isNull); }
    });
    test('runtimes', () {
      expect(parseRuntime('68 min'), const Duration(minutes: 68));
      expect(parseRuntime('23 min'), const Duration(minutes: 23));
      expect(parseRuntime('1h 30min'), const Duration(minutes: 90));
      expect(parseRuntime('2h'), const Duration(hours: 2));
      expect(parseRuntime('45'), const Duration(minutes: 45));
      for (final bad in [null, '', 'soon', '0', '0 min']) { expect(parseRuntime(bad), isNull); }
    });
    test('blendSpeed rises at once and falls slowly', () {
      expect(blendSpeed(null, 100), 100);
      expect(blendSpeed(100, 300), 300);
      expect(blendSpeed(400, 0), 300);
    });
  });

  group('rankStreams', () {
    test('direct links come first, external links and dead torrents are dropped', () {
      expect(_order([
        _s('1080p', seeds: 90),
        _s('480p', url: 'https://x.test/a'),
        _s('720p', external: 'https://netflix.test'),
        _s('1080p', seeds: 0),
      ]), ['480p direct', '1080p s90']);
    });

    test('a stream with no seeder count stays in play', () {
      expect(_order([_s('1080p')]).length, 1);
    });

    test('highest quality first, then seeders, up to the 1080p limit', () {
      expect(_order([
        _s('720p', seeds: 900),
        _s('1080p', seeds: 40),
        _s('1080p', seeds: 200),
        _s('4k', seeds: 900),
      ]), ['1080p s200', '1080p s40', '720p s900', '4k s900']);
    });

    test('within a quality, seeders per GB: a small well-seeded file beats a big one', () {
      expect(_order([_s('1080p', seeds: 300, size: '10 GB'), _s('1080p', seeds: 100, size: '2 GB')]),
        ['1080p s100', '1080p s300']);
      expect(_order([_s('1080p', seeds: 20, size: '1.5 GB'), _s('1080p', seeds: 400, size: '3 GB')]),
        ['1080p s400', '1080p s20'], reason: 'many more seeders outweigh a larger file');
      expect(_order([_s('720p', seeds: 50, size: '700 MB'), _s('1080p', seeds: 50, size: '9 GB')]),
        ['1080p s50', '720p s50'], reason: 'quality still comes first');
    });

    test('within a quality, a torrent of known size beats one of unknown size', () {
      expect(_order([_s('1080p', seeds: 900), _s('1080p', seeds: 40, size: '4 GB')]), ['1080p s40', '1080p s900']);
    });

    test('poorly seeded torrents fall behind well seeded ones', () {
      expect(_order([_s('1080p', seeds: 3), _s('720p', seeds: 40)]), ['720p s40', '1080p s3']);
    });

    test('metered networks stop at 720p, even with a fast measured speed', () {
      expect(_order([_s('1080p', seeds: 90), _s('720p', seeds: 40), _s('480p', seeds: 40)], metered: true),
        ['720p s40', '480p s40', '1080p s90']);
      expect(_order([_s('1080p', seeds: 90), _s('720p', seeds: 40)], metered: true, speed: 1 << 30),
        ['720p s40', '1080p s90']);
    });

    group('Maximum quality', () {
      final streams = [_s('4k', seeds: 90, size: '1 MB'), _s('1080p', seeds: 90), _s('720p', seeds: 40), _s('480p', seeds: 40)];

      test('each cap puts the qualities above it last, smallest first', () {
        expect(_order(streams, maxQuality: '1080p'), ['1080p s90', '720p s40', '480p s40', '4k s90']);
        expect(_order(streams, maxQuality: '720p'), ['720p s40', '480p s40', '1080p s90', '4k s90']);
        expect(_order(streams, maxQuality: '480p'), ['480p s40', '720p s40', '1080p s90', '4k s90']);
      });

      test('it lowers the automatic limit, never raises it', () {
        // TV with a fast measured speed would reach 4K by itself.
        final tv = (tv: true, speed: 1 << 30, runtime: const Duration(minutes: 90));
        expect(_order(streams, tv: tv.tv, speed: tv.speed, runtime: tv.runtime).first, '4k s90');
        expect(_order(streams, tv: tv.tv, speed: tv.speed, runtime: tv.runtime, maxQuality: '1080p').first, '1080p s90');
        // On metered the 720p limit stays, whatever the cap allows: the lower one wins.
        expect(_order(streams, metered: true, maxQuality: '1080p'), ['720p s40', '480p s40', '1080p s90', '4k s90']);
        expect(_order(streams, metered: true, maxQuality: '480p').first, '480p s40');
      });

      test('automatic leaves the ranking as it was', () {
        expect(_order(streams, maxQuality: null), _order(streams));
      });
    });

    test('a stream too big for the measured speed falls behind', () {
      const runtime = Duration(minutes: 100);
      final streams = [_s('1080p', seeds: 90, size: '12 GB'), _s('720p', seeds: 40, size: '1 GB')];
      // 12 GB in 100 min is about 2.1 MB/s; 1 GB about 175 KB/s.
      expect(_order(streams, runtime: runtime, speed: 1 << 20), ['720p s40', '1080p s90']);
      expect(_order(streams, runtime: runtime, speed: 4 << 20), ['1080p s90', '720p s40']);
    });

    test('headroom counts: a speed that only just matches the bitrate is not enough', () {
      const runtime = Duration(minutes: 100);
      final bitrate = parseSize('1 GB')! ~/ runtime.inSeconds;
      final streams = [_s('1080p', seeds: 90, size: '1 GB'), _s('720p', seeds: 40, size: '100 MB')];
      expect(_order(streams, runtime: runtime, speed: bitrate), ['720p s40', '1080p s90']);
      expect(_order(streams, runtime: runtime, speed: (bitrate * speedHeadroom).ceil()), ['1080p s90', '720p s40']);
    });

    test('without a size or runtime it ranks by quality and seeders alone', () {
      expect(_order([_s('1080p', seeds: 90, size: '60 GB'), _s('720p', seeds: 40)]), ['1080p s90', '720p s40']);
      expect(_order([_s('1080p', seeds: 90), _s('720p', seeds: 40)], runtime: const Duration(hours: 2)),
        ['1080p s90', '720p s40']);
    });

    test('with a measured speed, a stream known to fit beats one of unknown size', () {
      const runtime = Duration(minutes: 100);
      expect(_order([_s('Unknown', seeds: 300), _s('720p', seeds: 40, size: '500 MB')], runtime: runtime, speed: 1 << 20),
        ['720p s40', 'Unknown s300']);
    });

    test('over-limit streams come smallest overshoot first, as a last resort', () {
      expect(_order([_s('4k', seeds: 90), _s('1080p', seeds: 90)], metered: true), ['1080p s90', '4k s90']);
    });

    test('Android TV may reach 4K only on a measured speed', () {
      const runtime = Duration(minutes: 100);
      final streams = [_s('4k', seeds: 90, size: '10 GB'), _s('1080p', seeds: 90, size: '2 GB')];
      expect(_order(streams, tv: true, runtime: runtime), ['1080p s90', '4k s90']);
      expect(_order(streams, tv: true, runtime: runtime, speed: 1 << 30), ['4k s90', '1080p s90']);
      expect(_order(streams, tv: true, runtime: runtime, speed: 1 << 20), ['1080p s90', '4k s90'], reason: 'too slow for this file');
      expect(_order(streams, runtime: runtime, speed: 1 << 30), ['1080p s90', '4k s90'], reason: 'phones stay at 1080p');
      expect(_order([_s('4k', seeds: 90), _s('1080p', seeds: 90)], tv: true, speed: 1 << 30), ['1080p s90', '4k s90'],
        reason: 'a 4K file of unknown size can\'t be shown to fit');
    });

    test('foreign-language-only releases fall behind, unless the viewer asked for another language', () {
      final streams = [_s('1080p', seeds: 900, extra: ' 🇮🇹'), _s('720p', seeds: 40)];
      expect(_order(streams), ['720p s40', '1080p s900']);
      expect(_order(streams, foreignLast: false), ['1080p s900', '720p s40']);
    });

    test('English, Japanese and multi-audio flags are not foreign-only', () {
      expect(foreignOnly(_s('1080p', extra: ' 🇬🇧')), isFalse);
      expect(foreignOnly(_s('1080p', extra: ' 🇮🇹 / 🇬🇧')), isFalse);
      expect(foreignOnly(_s('1080p', extra: ' 🇯🇵')), isFalse);
      expect(foreignOnly(_s('1080p', extra: ' Multi Audio 🇮🇹')), isFalse);
      expect(foreignOnly(_s('1080p', extra: ' Dual Audio 🇮🇹')), isFalse);
      expect(foreignOnly(_s('1080p')), isFalse);
      expect(foreignOnly(_s('1080p', extra: ' 🇮🇹')), isTrue);
    });

    test('the same torrent file listed twice counts once', () {
      expect(_order([_s('1080p', seeds: 90, hash: 'abc'), _s('1080p', seeds: 90, hash: 'abc')]).length, 1);
    });
  });
}
