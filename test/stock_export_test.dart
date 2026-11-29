// Real-font renders of the Reel Ledger kit and the Up Next pilot for review (design/stock-spec.md §7).
// flutter test test/stock_export_test.dart --dart-define=EXPORT_STOCK=true  →  build/stock-visual/*.png
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flick/addons.dart';
import 'package:flick/kit/cached_image.dart';
import 'package:flick/live.dart';
import 'package:flick/screens/live_queue.dart';
import 'package:flick/screens/sources.dart';
import 'package:flick/kit/focus.dart';
import 'package:flick/kit/notice.dart';
import 'package:flick/kit/pressable.dart';
import 'package:flick/screens/playback_failure.dart';
import 'package:flick/playback.dart' show Playback;
import 'package:flick/stall.dart' show BufferPhase;
import 'package:flick/screens/tv_player.dart';
import 'package:flick/screens/upnext.dart';
import 'package:flick/state.dart';
import 'package:flick/theme.dart';
import 'package:flick/upnext.dart';
import 'package:flick/widgets.dart' show NetImage;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _thumb = 'https://stock.test/thumb.jpg';
const _missing = 'https://stock.test/missing.jpg';

void main() {
  if (!const bool.fromEnvironment('EXPORT_STOCK')) return;

  testWidgets('export the Reel Ledger kit and Up Next', (tester) async {
    final previousClient = CachedImage.client;
    addTearDown(() => CachedImage.client = previousClient);
    addTearDown(tester.view.reset);
    addTearDown(() => device.tv = false);
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    addTearDown(() => FocusManager.instance.highlightStrategy = FocusHighlightStrategy.automatic);
    await tester.runAsync(() async {
      final art = await File('build/stock-art/thumb.jpg').readAsBytes();
      CachedImage.client = MockClient((request) async =>
          request.url.toString() == _thumb ? http.Response.bytes(art, 200) : http.Response('', 404));
      final font = FontLoader('Manrope');
      for (final weight in [400, 500, 600, 700, 800]) { font.addFont(rootBundle.load('assets/fonts/Manrope-$weight.ttf')); }
      await font.load();
      await (FontLoader('RobotoMono')..addFont(rootBundle.load('assets/fonts/RobotoMono-500.ttf'))).load();
      final icons = FontLoader('MaterialIcons')..addFont(File(
          '${Platform.environment['FLUTTER_ROOT'] ?? 'C:/src/flutter'}/bin/cache/artifacts/material_fonts/materialicons-regular.otf')
          .readAsBytes().then((bytes) => ByteData.sublistView(bytes)));
      await icons.load();
    });

    final boundary = GlobalKey();
    // TV renders use a real TV's density: 1920×1080 pixels at 2× is 960×540 dp.
    // [focusIn]: focus the first FocusFrame inside it (deterministic, like a Tab press), in traditional highlight mode.
    Future<void> shot(String name, Size size, double scale, Widget body,
        {bool tv = false, FocusNode? focus, Finder? focusIn, Future<void> Function()? after}) async {
      final dpr = tv ? 2.0 : 1.0;
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = dpr;
      size = size / dpr;
      device.tv = tv;
      await tester.pumpWidget(RepaintBoundary(key: boundary, child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: flickTheme(tv: tv),
        home: MediaQuery(
          data: MediaQueryData(size: size, devicePixelRatio: dpr, textScaler: TextScaler.linear(scale)),
          child: Scaffold(backgroundColor: FlickTokens.background, body: body),
        ),
      )));
      for (var i = 0; i < 4; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
        await tester.pump(const Duration(milliseconds: 120));
      }
      if (focus != null || focusIn != null) {
        FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
        (focus ?? tester.widget<FocusableActionDetector>(find.descendant(of: focusIn!,
            matching: find.byType(FocusableActionDetector)).first).focusNode!).requestFocus();
        await tester.pump(const Duration(milliseconds: 300));
      }
      if (after != null) {
        await after();
        await tester.pump(const Duration(milliseconds: 300));
      }
      expect(tester.takeException(), isNull, reason: name);
      await tester.runAsync(() async {
        final image = await (boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage(pixelRatio: dpr);
        try {
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          final file = File('build/stock-visual/$name.png');
          await file.parent.create(recursive: true);
          await file.writeAsBytes(bytes!.buffer.asUint8List());
        } finally {
          image.dispose();
        }
      });
      FocusManager.instance.highlightStrategy = FocusHighlightStrategy.automatic;
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 300));
    }

    // —— Up Next over a frame, as the player places it ——
    Widget player(Widget card, {bool tv = false}) => Stack(fit: StackFit.expand, children: [
          const Opacity(opacity: 0.55, child: NetImage(_thumb, icon: false)),
          Padding(
            padding: tv ? const EdgeInsets.fromLTRB(48, 27, 48, 120) : const EdgeInsets.only(right: 12, bottom: 76),
            child: Align(alignment: Alignment.bottomRight, child: card),
          ),
        ]);
    UpNextCard card(UpNextView view, {String thumb = _thumb, bool autoplay = true}) => UpNextCard(
        view: view, episode: (label: 'S2 E4', title: 'Woe’s Hollow', thumbnail: thumb), autoplay: autoplay,
        onNext: () {}, onDismiss: () {}, onAutoplay: (_) {});
    const idle = (visible: true, countdown: null, secondsLeft: 10, resolving: false);
    const counting = (visible: true, countdown: 0.4, secondsLeft: 6, resolving: false);
    const finding = (visible: true, countdown: null, secondsLeft: 10, resolving: true);

    for (final scale in [1.0, 1.3]) {
      const phone = Size(640, 360);
      await shot('upnext-phone-$scale-counting', phone, scale, player(card(counting)));
      await shot('upnext-phone-$scale-finding', phone, scale, player(card(finding)));
      await shot('upnext-phone-$scale-idle', phone, scale, player(card(idle, autoplay: false)));
      await shot('upnext-phone-$scale-counting-nothumb', phone, scale, player(card(counting, thumb: _missing)));
      await shot('upnext-phone-$scale-finding-nothumb', phone, scale, player(card(finding, thumb: _missing)));
    }
    await shot('upnext-tv-counting', const Size(1920, 1080), 1, player(card(counting), tv: true), tv: true);
    await shot('upnext-tv-finding', const Size(1920, 1080), 1, player(card(finding), tv: true), tv: true);

    // —— Glyph sheet, 4× so the strokes can be checked (incl. the reel's displaced rim) ——
    await shot('glyphs', const Size(760, 160), 1, Center(child: Wrap(spacing: 24, children: [
      for (final glyph in LedgerGlyph.values)
        Column(mainAxisSize: MainAxisSize.min, children: [
          LedgerGlyphIcon(glyph, size: 96),
          Text(glyph.name, style: FlickText.metadata),
        ]),
    ])));

    // The Next row focused on Windows (no lift): the plate has to carry focus in every state.
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    for (final (name, view) in [('idle', idle), ('counting', counting), ('finding', finding)]) {
      await shot('upnext-desktop-$name-focused', const Size(1280, 720), 1, player(card(view, autoplay: name != 'idle')),
          focusIn: find.byType(UpNextCard));
    }
    debugDefaultTargetPlatformOverride = null;

    // A focused primary beside a secondary at the notice spacing (12): the plate must not touch or merge.
    for (final tv in [false, true]) {
      if (!tv) debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      final node = FocusNode();
      await shot('focus-${tv ? 'tv' : 'desktop'}-neighbours', tv ? const Size(960, 300) : const Size(480, 150), 1,
          Center(child: Wrap(spacing: 12, children: [
            FlickButton('Choose another source', kind: FlickButtonKind.primary, notice: true, focusNode: node, onPressed: () {}),
            FlickButton('Add a source', notice: true, onPressed: () {}),
          ])), tv: tv, focus: node);
      node.dispose();
      debugDefaultTargetPlatformOverride = null;
    }

    // —— Playback failure (spec §4) ——
    PlaybackFailure failure({bool retrying = false, String? episode = 'E04', String? escape = 'Choose another server'}) =>
        PlaybackFailure(cause: "The source didn't respond or the file can't be played.", retrying: retrying,
            onRetry: () {}, escapeLabel: escape, onEscape: () {}, episode: episode,
            context: episode == null ? 'Doctor Strange' : 'Severance · S2 E4', poster: _thumb);
    for (final scale in [1.0, 1.3]) {
      await shot('failure-phone-$scale', const Size(640, 360), scale, failure());
      await shot('failure-phone-portrait-$scale', const Size(360, 640), scale, failure());
    }
    await shot('failure-phone-film-retrying', const Size(640, 360), 1, failure(retrying: true, episode: null, escape: 'Back'));
    const Playback episodePlayback = (scope: null, title: 'Severance', subtitle: null, logo: null, poster: null, type: 'series',
        videoId: 'tt11280740:2:4', season: 2, episode: 4, meta: null);
    Widget tvFailure() => TvPlayerControls(
          title: 'Severance', position: Duration.zero, duration: const Duration(minutes: 50), buffer: Duration.zero,
          playing: false, panel: false, tracks: const SizedBox(), muted: false, onVolume: (_) async {},
          buffering: (phase: BufferPhase.starting, progress: null), poster: _thumb,
          error: 'Failed', failureEpisode: failureEpisode(episodePlayback), failureContext: failureContext(episodePlayback),
          onChooseSource: () {}, onToggle: () {}, onSeek: (_) {}, onExit: () {}, onTracks: () {}, onCloseTracks: () {}, onRetry: () {});
    await shot('failure-tv', const Size(1920, 1080), 1, tvFailure(), tv: true);
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    await shot('failure-desktop-focused', const Size(1280, 720), 1, tvFailure(), focusIn: find.byType(PlaybackFailure));
    debugDefaultTargetPlatformOverride = null;

    // —— Buttons: kinds × states ——
    Widget matrix() => Padding(
          padding: const EdgeInsets.all(20),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final (name, busy, enabled) in [('idle', false, true), ('busy', true, true), ('disabled', false, false)])
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  SizedBox(width: 64, child: Text(name, style: FlickText.metadata)),
                  FlickButton('Retry', kind: FlickButtonKind.primary, busy: busy, onPressed: enabled ? () {} : null),
                  FlickButton('Refresh', busy: busy, onPressed: enabled ? () {} : null),
                  FlickButton('Back', kind: FlickButtonKind.quiet, busy: busy, onPressed: enabled ? () {} : null),
                  FlickButton('Remove', kind: FlickButtonKind.danger, busy: busy, onPressed: enabled ? () {} : null),
                  FlickButton.icon(Icons.remove_circle_outline, label: 'Remove', kind: FlickButtonKind.dangerQuiet, busy: busy,
                      onPressed: enabled ? () {} : null),
                  FlickButton.icon(Icons.play_arrow, label: 'Play', kind: FlickButtonKind.play, busy: busy,
                      onPressed: enabled ? () {} : null),
                ]),
              ),
          ]),
        );
    await shot('buttons-phone', const Size(360, 640), 1, matrix());
    await shot('buttons-phone-1.3', const Size(360, 640), 1.3, matrix());
    for (final kind in FlickButtonKind.values) {
      final node = FocusNode();
      final button = kind == FlickButtonKind.play
          ? FlickButton.icon(Icons.play_arrow, label: 'Play', kind: kind, focusNode: node, onPressed: () {})
          : FlickButton(kind.name, kind: kind, focusNode: node, onPressed: () {});
      final idle = kind == FlickButtonKind.play
          ? FlickButton.icon(Icons.play_arrow, label: 'Play', kind: kind, onPressed: () {})
          : FlickButton(kind.name, kind: kind, onPressed: () {});
      // Idle on the left, focused on the right, in one image.
      final pair = Center(child: Row(mainAxisSize: MainAxisSize.min, children: [idle, const SizedBox(width: 40), button]));
      await shot('focus-tv-${kind.name}', const Size(960, 400), 1, pair, tv: true, focus: node);
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      await shot('focus-desktop-${kind.name}', const Size(480, 200), 1, pair, focus: node);
      debugDefaultTargetPlatformOverride = null;
      node.dispose();
    }

    // —— Notices ——
    Widget notices() => ListView(padding: const EdgeInsets.all(20), children: [
          FlickNotice(sentence: 'Nothing found for “dune”', resultCount: 0, actions: [
            FlickButton('Clear search', kind: FlickButtonKind.primary, notice: true, onPressed: () {}),
          ]),
          const SizedBox(height: 16),
          FlickNotice(sentence: 'Couldn’t load these titles', cause: 'The source took too long to answer.',
              glyph: LedgerGlyph.source, actions: [
                FlickButton('Retry', kind: FlickButtonKind.primary, notice: true, busy: true, busyLabel: 'Retrying',
                    onPressed: () {}),
              ]),
          const SizedBox(height: 16),
          FlickNotice(sentence: 'You’re offline', cause: 'Saved downloads still play.', glyph: LedgerGlyph.offline,
              actions: [
                FlickButton('Retry', kind: FlickButtonKind.primary, notice: true, onPressed: () {}),
                FlickButton('Downloads', kind: FlickButtonKind.quiet, notice: true, onPressed: () {}),
              ]),
          const SizedBox(height: 16),
          FlickNotice(sentence: 'No titles in this catalog yet', glyph: LedgerGlyph.empty, actions: [
            FlickButton('Add sources', kind: FlickButtonKind.primary, notice: true, onPressed: () {}),
          ]),
        ]);
    Widget streams() => ListView(padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 20), children: [
          Text('Streams', style: FlickText.railHeading),
          const SizedBox(height: 8),
          FlickNotice(sentence: 'Torrentio didn’t answer', cause: 'Timed out', glyph: LedgerGlyph.source,
              layout: NoticeLayout.inline, actions: [FlickButton('Retry', notice: true, onPressed: () {})]),
          FlickNotice(sentence: 'No 4K streams from this source', glyph: LedgerGlyph.noStreams,
              layout: NoticeLayout.inline),
          FlickNotice(sentence: 'No streams for this episode', cause: 'Asked Torrentio, MediaFusion',
              glyph: LedgerGlyph.noStreams, layout: NoticeLayout.inline, actions: [
                FlickButton('Refresh', notice: true, onPressed: () {}),
                FlickButton('Add a source', kind: FlickButtonKind.quiet, notice: true, onPressed: () {}),
              ]),
          FlickNotice(sentence: 'MediaFusion didn’t answer', glyph: LedgerGlyph.source, layout: NoticeLayout.inline,
              actions: [FlickButton('Retry', busy: true, busyLabel: 'Retrying', notice: true, onPressed: () {})]),
        ]);
    for (final scale in [1.0, 1.3]) {
      await shot('notices-phone-$scale', const Size(360, 900), scale, notices());
      await shot('streams-phone-$scale', const Size(360, 640), scale, streams());
    }
    await shot('notices-tv', const Size(1920, 1080), 1, notices(), tv: true);
    await shot('streams-tv', const Size(1920, 1080), 1, streams(), tv: true);

    // —— Live queue and Sources rows (critic finding 12) ——
    final queued = [
      for (final (i, n) in [(10, 'Arsenal v Chelsea'), (11, 'Madrid v Barcelona'), (12, 'Lakers v Celtics')])
        (id: i, sport: 1, name: n, league: 'Premier League', start: DateTime(2026, 11, 2), status: 100),
    ];
    for (final event in liveQueue.items.toList()) { liveQueue.remove(event); }
    for (final event in queued) { liveQueue.add(event); }
    addTearDown(() { for (final event in liveQueue.items.toList()) { liveQueue.remove(event); } });
    final liveNow = (id: 1, sport: 1, name: 'Current game', league: 'League', start: DateTime(2026, 11, 2), status: 100);
    Widget livePanel() => LiveQueuePanel(client: _ExportLive(), event: liveNow,
        channel: (id: 1, sport: 1, eventId: 1, site: 20, name: 'Server 1', available: true), onSwitch: (_, _) async => true);
    // On TV the panel is the 400 dp playback sidebar, right-aligned on the canvas.
    Widget sidebar() => Align(alignment: Alignment.centerRight,
        child: SizedBox(width: FlickTv.tracksPanel, child: livePanel()));
    final firstRow = find.ancestor(of: find.text('Arsenal v Chelsea'), matching: find.byType(FocusFrame)).first;
    await shot('live-queue-tv-focused', const Size(1920, 1080), 1, sidebar(), tv: true, focusIn: firstRow);
    await shot('live-queue-tv-channels', const Size(1920, 1080), 1, sidebar(), tv: true,
        focusIn: firstRow, after: () async {
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
    });
    for (final scale in [1.0, 1.3]) {
      await shot('live-queue-phone-$scale', const Size(360, 700), scale, livePanel());
    }

    final previousAddons = addons;
    addTearDown(() => addons = previousAddons);
    addons = _ExportAddons([
      _ExportAddon('cinemeta', 'Cinemeta', bundled: true, locked: true, capability: 'Catalogs · Title details'),
      _ExportAddon('pdm', 'Public Domain Movies', bundled: true, capability: 'Catalogs · Torrents'),
      _ExportAddon('northstar', 'Northstar'),
      _ExportAddon('atlas', 'Atlas'),
    ]);
    await shot('sources-tv-remove-focused', const Size(1920, 1080), 1, const SourcesList(), tv: true,
        focusIn: find.ancestor(of: find.text('Northstar'), matching: find.byType(FocusFrame)).first);
    await shot('sources-tv-undo-focused', const Size(1920, 1080), 1, const SourcesList(), tv: true,
        focusIn: find.ancestor(of: find.text('Northstar'), matching: find.byType(FocusFrame)).first, after: () async {
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
    });
    await shot('sources-phone', const Size(360, 640), 1, const SourcesList());
  });
}

class _ExportLive extends LiveClient {
  @override
  Future<List<LiveEvent>> events(int sport) async => [
        (id: 20, sport: sport, name: 'Napoli v Roma', league: 'Serie A', start: DateTime(2026, 11, 2), status: 100),
        (id: 21, sport: sport, name: 'Porto v Benfica', league: 'Primeira Liga', start: DateTime(2026, 11, 2), status: 100),
      ];
  @override
  Future<List<LiveChannel>> channels(LiveEvent event) async => [
        for (final (i, ok) in [(1, true), (2, true), (3, false)])
          (id: i, sport: event.sport, eventId: event.id, site: 20, name: 'Server $i', available: ok),
      ];
  @override
  Future<void> cancelPrepared() async {}
}

class _ExportAddon implements Addon {
  _ExportAddon(this.id, this.name, {this.bundled = false, this.locked = false, this.capability = 'Streams · Movies & series'});
  @override
  String get scopeId => id;
  @override
  final String id, name, capability;
  @override
  final bool bundled, locked;
  @override
  String get base => 'https://$id.example';
  @override
  bool serves(String resource, String type, String id) => false;
  @override
  List<Catalog> get catalogs => const [];
}

class _ExportAddons extends Addons {
  _ExportAddons(this.list);
  final List<Addon> list;
  final removedAt = <Addon, int>{};
  @override
  List<Addon> get all => list;
  @override
  bool isEnabled(Addon a) => true;
  @override
  Future<void> remove(Addon a) async { removedAt[a] = list.indexOf(a); list.remove(a); notifyListeners(); }
  @override
  Future<void> restore(Addon a) async { list.insert(removedAt.remove(a)!, a); notifyListeners(); }
}
