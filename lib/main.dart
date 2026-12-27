import 'dart:async';

import 'package:flutter/gestures.dart' show kBackMouseButton;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path_provider/path_provider.dart';
import 'desktop_fullscreen.dart';
import 'companion.dart';
import 'companion_playback.dart';
import 'screens/companion.dart';
import 'screens/continue_watching.dart' show WatchSourcesScreen;
import 'screens/player.dart' show PlayerScreen;

import 'kit/cached_image.dart';
import 'kit/focus.dart';
import 'kit/rail.dart';
import 'screens/discover.dart';
import 'screens/home.dart' show homeRouteObserver;
import 'screens/incoming.dart';
import 'screens/anime.dart';
import 'screens/downloads.dart';
import 'screens/live.dart';
import 'screens/sources.dart';
import 'screens/settings.dart';
import 'screens/torrent.dart';
import 'state.dart';
import 'theme.dart';
import 'torrent.dart';
import 'widgets.dart';
import 'moviepire.dart';
import 'net_speed.dart';
import 'screens/windows_moviepire.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  if (device.desktop) {
    final browser = WindowsMoviepire(_navigator);
    Moviepire.desktopResolve = browser.resolve;
    Moviepire.desktopCancel = browser.cancel;
  }
  MediaKit.ensureInitialized();
  // Home's rows and artwork are kept on disk for a cold or offline start.
  addons.cacheDir = CachedImage.directory = getApplicationCacheDirectory;
  await settings.load();
  // None of these reads another's state, so they load side by side. Debug builds print what each cost.
  final tv = _timed('isTv', isTv());
  await Future.wait([
    _timed('downloads', downloads.launch()),
    _timed('addons', addons.load()),
    _timed('saved', saved.load()),
    _timed('history', history.load()),
    _timed('movieQueue', movieQueue.load()),
    tv,
  ]);
  // Windows uses the landscape TV shell (rail, two-pane Title) with mouse and keyboard.
  device.tv = device.desktop || await tv;
  companion.onCommand = companionPlayback.handle;
  companionPlayback.onStart = (message) => startCompanionPlayback(message, _navigator);
  await companion.init(receiver: device.tv, defaultName: device.desktop ? 'Flick desktop' : device.tv ? 'Flick TV' : 'Flick phone');
  // The remote is a keyboard: the ring shows from the first frame, even before a key press.
  if (device.tv) FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
  runApp(const FlickApp());
  // After Home's first artwork, so the test doesn't slow it down.
  unawaited(Future.delayed(const Duration(seconds: 5), measureLink));
  if (args.contains('--resume-after-gpu-reset')) _resumeAfterGpuReset(fullscreen: args.contains('--fullscreen'));
}

/// The Windows supervisor restarted the app because the GPU context was lost (windows/runner/supervisor.cpp):
/// pick the latest video up at its checkpoint, on the same server, as Continue Watching would.
void _resumeAfterGpuReset({required bool fullscreen}) {
  final progress = history.entries.firstOrNull;
  if (progress == null) return;
  PlayerScreen.fullscreenOnOpen = fullscreen;
  WidgetsBinding.instance.addPostFrameCallback((_) =>
      _navigator.currentState?.push(MaterialPageRoute<void>(builder: (_) => WatchSourcesScreen(progress))));
}

Future<T> _timed<T>(String name, Future<T> work) {
  final watch = Stopwatch()..start();
  return work.whenComplete(() => debugPrint('startup $name: ${watch.elapsedMilliseconds} ms'));
}

/// The first vertical scroll view under [context] returns to its top: a second tap on the current tab.
void scrollToTop(BuildContext context) {
  ScrollPosition? found;
  void visit(Element e) {
    if (found != null) return;
    if (e is StatefulElement && e.state is ScrollableState) {
      final p = (e.state as ScrollableState).position;
      if (p.axis == Axis.vertical) {
        found = p;
        return;
      }
    }
    e.visitChildren(visit);
  }

  context.visitChildElements(visit);
  final p = found;
  if (p == null || p.pixels == 0) return;
  MediaQuery.disableAnimationsOf(context)
      ? p.jumpTo(0)
      : p.animateTo(0, duration: FlickTokens.stateDuration, curve: FlickTokens.curveOut);
}

final _navigator = GlobalKey<NavigatorState>();

class FlickApp extends StatelessWidget {
  const FlickApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Flick',
        navigatorKey: _navigator,
        navigatorObservers: [homeRouteObserver],
        routes: {'/sources': (_) => const SourcesScreen()},
        debugShowCheckedModeBanner: false,
        theme: flickTheme(tv: device.tv),
        shortcuts: device.tv ? tvShortcuts : null,
        actions: device.desktop
            ? {
                ...WidgetsApp.defaultActions,
                BackIntent: CallbackAction<BackIntent>(onInvoke: (_) => _navigator.currentState?.maybePop()),
                FullscreenIntent: CallbackAction<FullscreenIntent>(
                  onInvoke: (_) => toggleDesktopFullscreen().catchError((Object e) => debugPrint('fullscreen: $e')),
                ),
              }
            : null,
        scrollBehavior: device.desktop ? const DesktopScroll() : null,
        builder: (_, child) => device.desktop
            ? Listener(
                // The mouse's back button is Back, like Escape.
                onPointerDown: (e) {
                  if (e.buttons & kBackMouseButton != 0) _navigator.currentState?.maybePop();
                },
                child: CompanionReceiverPrompts(navigatorKey: _navigator,
                  child: TvScale(child: SplashHandoff(child: IncomingListener(navigatorKey: _navigator, child: child!)))),
              )
            : CompanionReceiverPrompts(navigatorKey: _navigator,
                child: SplashHandoff(child: IncomingListener(navigatorKey: _navigator, child: child!))),
        home: const Shell(),
      );
}

/// Bottom navigation on phone; [FlickRail] adds Sources on TV.
class Shell extends StatefulWidget {
  const Shell({super.key});

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int _tab = 0;
  final _phoneTabs = List.generate(5, (_) => GlobalKey());

  // TV only. One scope per tab remembers its last focused item; Left at a tab's edge searches the shell.
  final _rail = FocusScopeNode(debugLabel: 'rail');
  final _tabs = List.generate(
      6, (i) => FocusScopeNode(debugLabel: 'tab $i', directionalTraversalEdgeBehavior: TraversalEdgeBehavior.parentScope));

  @override
  void initState() {
    super.initState();
    shellTab.addListener(_asked);
    // Launch is the first entry into Discover.
    if (device.tv) WidgetsBinding.instance.addPostFrameCallback((_) => _enter());
  }

  @override
  void dispose() {
    shellTab.removeListener(_asked);
    _rail.dispose();
    for (final t in _tabs) {
      t.dispose();
    }
    super.dispose();
  }

  /// Into the selected tab: its remembered item, else its [InitialFocus]; with neither, focus stays on the rail.
  final _visited = <int>{};

  void _enter() => enterScope(_tabs[_tab]);

  /// A page above the shell asked for a tab (Title's "Downloads").
  void _asked() {
    final tab = shellTab.value;
    if (tab == null || !mounted) return;
    shellTab.value = null;
    device.tv ? _select(tab) : setState(() => _tab = tab);
  }

  void _select(int i) {
    setState(() => _tab = i);
    // The tab becomes focusable once the IndexedStack shows it.
    WidgetsBinding.instance.addPostFrameCallback((_) => _enter());
  }

  /// TV Back at the shell (system Back too): an open search or panel in the content closes first (it handles
  /// [DismissIntent], like Escape, and answers true); then content goes to the rail's selected item; the rail
  /// leaves the app.
  void _back() {
    final focus = primaryFocus?.context;
    if (_rail.hasFocus) {
      SystemNavigator.pop();
    } else if (focus == null || Actions.maybeInvoke(focus, const DismissIntent()) != true) {
      _rail.requestFocus();
    }
  }

  @override
  Widget build(BuildContext context) => context.tv ? _tv() : _phone();

  Widget _tv() => PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _back();
        },
        child: Scaffold(
          body: Stack(children: [
            Padding(
              padding: EdgeInsets.only(left: FlickTv.railColumn + FlickTv.contentGap),
              child: IndexedStack(index: _tab, children: [
                for (final (i, tab) in [
                  DiscoverScreen(active: _tab == 0, onAddSources: () => _select(4)),
                  AnimeTab(onAddSources: () => _select(4)),
                  LiveTab(active: _tab == 2),
                  const DownloadsScreen(),
                  const SourcesScreen(),
                  const SettingsScreen(),
                ].indexed)
                  // Only the visible tab's posters fly: a title in two tabs' grids would be two Heroes with one tag.
                  FocusScope(node: _tabs[i], child: HeroMode(enabled: i == _tab, child: tab)),
              ]),
            ),
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              width: FlickTv.railExpanded,
              child: FlickRail(
                scope: _rail,
                destinations: const [
                  (icon: Icons.explore_outlined, label: 'Discover'),
                  (icon: animeIcon, label: 'Anime'),
                  (icon: Icons.live_tv_outlined, label: 'Live'),
                  (icon: Icons.download_outlined, label: 'Downloads'),
                  (icon: Icons.extension_outlined, label: 'Sources'),
                ],
                bottom: (icon: Icons.settings_outlined, label: 'Settings'),
                selected: _tab,
                onSelect: _select,
                onRight: _enter,
              ),
            ),
          ]),
        ),
      );

  // Back on another tab returns to Discover; Back on Discover leaves the app.
  Widget _phone() => PopScope(
      canPop: _tab == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => _tab = 0);
      },
      child: Scaffold(
        // Discover and Anime draw their own headers.
        appBar: _tab == 3 ? _downloadsBar() : null,
        // A tab is built on its first visit and kept after: at launch Anime asked for a catalog and Downloads for its
        // storage figures before anyone opened them.
        body: IndexedStack(index: _tab, children: [
          for (final (i, tab) in [DiscoverScreen(active: _tab == 0), const AnimeTab(), LiveTab(active: _tab == 2), const DownloadsScreen(), const SettingsScreen()].indexed)
            KeyedSubtree(key: _phoneTabs[i], child: (_visited..add(_tab)).contains(i) ? tab : const SizedBox.shrink()),
        ]),
        bottomNavigationBar: Column(mainAxisSize: MainAxisSize.min, children: [
          const CompanionStrip(),
          // Five labels share a phone's width: past this, "Downloads" would break across two lines.
          MediaQuery.withClampedTextScaling(maxScaleFactor: 1.1, child: NavigationBar(
          selectedIndex: _tab,
          onDestinationSelected: (i) => i == _tab ? scrollToTop(_phoneTabs[i].currentContext!) : setState(() => _tab = i),
          destinations: const [
            NavigationDestination(
                icon: Icon(Icons.explore_outlined), selectedIcon: Icon(Icons.explore), label: 'Discover'),
            NavigationDestination(
                icon: AnimeGlyph(), selectedIcon: AnimeGlyph(filled: true), label: 'Anime'),
            NavigationDestination(
                icon: Icon(Icons.live_tv_outlined), selectedIcon: Icon(Icons.live_tv), label: 'Live'),
            NavigationDestination(
                icon: Icon(Icons.download_outlined), selectedIcon: Icon(Icons.download), label: 'Downloads'),
            NavigationDestination(
                icon: Icon(Icons.settings_outlined), selectedIcon: Icon(Icons.settings), label: 'Settings'),
          ],
        )),
        ]),
      ));
}

AppBar _downloadsBar() => AppBar(title: const Text('Downloads'), actions: const [MagnetButton()]);
