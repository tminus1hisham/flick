import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_ota_update/flutter_ota_update.dart';

import '../addons.dart';
import '../state.dart';
import '../theme.dart';
import '../widgets.dart';
import '../kit/focus.dart';
import '../kit/notice.dart';
import '../kit/pressable.dart';
import '../kit/refresh.dart';
import '../kit/tv_surface.dart';
import 'home.dart' show HomeAction;

/// D4 Sources as its own page: the route and the TV rail tab.
class SourcesScreen extends StatelessWidget {
  const SourcesScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: context.tv ? null : AppBar(title: const Text('Sources'), toolbarHeight: 48),
    body: TvSurface(title: 'Sources', back: Navigator.canPop(context), child: const SourcesList()),
  );
}

/// Installed addons (bundled with switches, user-added with remove + inline Undo) and a collapsed
/// form to add one by its link. Stays alive inside Settings, so changing stop keeps scroll, draft and Undo.
class SourcesList extends StatefulWidget {
  const SourcesList({super.key});

  @override
  State<SourcesList> createState() => _SourcesListState();
}

class _SourcesListState extends State<SourcesList> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  final _url = TextEditingController();
  final _field = FocusNode();
  bool _busy = false;
  bool _adding = false;
  String? _error;

  /// Switch values awaiting `setEnabled`, so the switch moves on tap.
  final _pending = <String, bool>{};
  ({Addon addon, bool on, Object error})? _toggleError;

  /// User addons removed this visit, with their index among user rows; Undo lasts while on D4.
  final _removed = <Addon, int>{};

  /// Rows present on entry appear at once; ones added here fade in.
  final _initial = {for (final a in addons.all) a.id};

  @override
  void dispose() {
    _url.dispose();
    _field.dispose();
    super.dispose();
  }

  Future<void> _toggle(Addon a, bool on) async {
    HapticFeedback.selectionClick();
    setState(() {
      _pending[a.id] = on;
      _toggleError = null;
    });
    try {
      await addons.setEnabled(a, on);
    } catch (e) {
      if (mounted) setState(() => _toggleError = (addon: a, on: on, error: e));
    } finally {
      if (mounted) setState(() => _pending.remove(a.id));
    }
  }

  void _toggleAdding() {
    setState(() => _adding = !_adding);
    // On TV the field waits for Down and OK: focus never lands on a text field unasked.
    if (_adding && !context.tv) WidgetsBinding.instance.addPostFrameCallback((_) => _field.requestFocus());
  }

  Future<void> _paste() async {
    final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text?.trim();
    if (!mounted || text == null || text.isEmpty) return;
    setState(() => _error = null);
    _url.value = TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length));
  }

  Future<void> _add() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await addons.add(_url.text.trim());
      if (!mounted) return;
      _url.clear();
      _adding = false;
    } on AddonException catch (e) {
      _error = switch (e.kind) {
        AddonError.invalid => "That isn't a Stremio addon link",
        AddonError.timeout => friendlyError(e),
        AddonError.unreachable => "Couldn't reach it. Check the link and your connection.",
        AddonError.duplicate => 'Already added',
        AddonError.server => "The addon's server had a problem. Try again in a moment.",
      };
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _remove(Addon a, int index) {
    setState(() => _removed[a] = index);
    addons.remove(a);
  }

  void _undo(Addon a) {
    setState(() => _removed.remove(a));
    addons.restore(a);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final fade = MediaQuery.disableAnimationsOf(context) ? Duration.zero : FlickTokens.artworkFadeDuration;
    return FlickRefresh(
      onRefresh: () async { setState(() {}); }, child: ListenableBuilder(
      listenable: addons,
      builder: (context, _) {
        final all = addons.all;
        final user = all.where((a) => !a.bundled && !_removed.containsKey(a)).toList();
        for (final e in _removed.entries.toList()..sort((a, b) => a.value.compareTo(b.value))) {
          user.insert(e.value.clamp(0, user.length), e.key);
        }
        return ListView(
          // Every row, so the end is measured rather than guessed from the rows built so far: a jump there clears the dial.
          cacheExtent: 4000,
          padding: panelPadding(context),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: FlickTokens.pageGutter),
              child: Semantics(expanded: _adding, child: HomeAction('Add a source', _adding ? Icons.close : Icons.add, _toggleAdding)),
            ),
            Unfold(open: _adding, child: Padding(padding: const EdgeInsets.only(top: 8), child: _form())),
            const SizedBox(height: 12),
            // Directly under the action, so a source just added is seen arriving.
            const _Label('Added by you'),
            if (user.isEmpty)
              FlickNotice(
                layout: NoticeLayout.inline,
                quiet: true,
                glyph: LedgerGlyph.empty,
                sentence: 'No user-added sources.',
                cause: context.tv
                    ? 'Choose Add a source and enter an addon link.'
                    : 'Tap Add a source and paste an addon link.',
              ),
            for (final (i, a) in user.indexed)
              if (context.tv)
                // The whole row is one remote stop (Down reaches it, Select removes, Select again undoes), keyed so
                // focus stays on it through Remove and Undo; the trailing word only names the action.
                RevealArea(key: ValueKey(a.scopeId), child: FocusFrame(
                  key: ValueKey('act ${a.scopeId}'),
                  semanticLabel: _removed.containsKey(a) ? 'Undo removing ${a.name}' : 'Remove ${a.name}',
                  onActivate: () => _removed.containsKey(a) ? _undo(a) : _remove(a, i),
                  // Clicks too: Windows uses this TV layout with a mouse.
                  child: Pressable(enabled: true, child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    excludeFromSemantics: true,
                    onTap: () => _removed.containsKey(a) ? _undo(a) : _remove(a, i),
                    child: LedgerRow(
                    title: _removed.containsKey(a) ? '${a.name} removed' : a.name,
                    subtitle: a.capability,
                    trailing: ExcludeSemantics(child: Text(_removed.containsKey(a) ? 'Undo' : 'Remove',
                        style: FlickTv.body.copyWith(fontWeight: FontWeight.w700,
                            color: _removed.containsKey(a) ? FlickTokens.textPrimary : FlickTokens.danger))),
                  ),
                  )),
                ))
              else AnimatedSwitcher(
                duration: fade,
                child: _removed.containsKey(a)
                    ? _UndoRow(a, key: ValueKey('undo ${a.id}'), onUndo: () => _undo(a))
                    : _FadeIn(
                        key: ValueKey(a.id),
                        duration: _initial.contains(a.id) ? Duration.zero : fade,
                        child: LedgerRow(
                          title: a.name,
                          subtitle: a.capability,
                          trailing: FlickButton.icon(
                            Icons.remove_circle_outline,
                            label: 'Remove ${a.name}',
                            tooltip: 'Remove ${a.name}',
                            kind: FlickButtonKind.dangerQuiet,
                            onPressed: () => _remove(a, i),
                          ),
                        ),
                      ),
              ),
            const SizedBox(height: 12),
            const _Label('Built-in'),
            // One keyed slot per addon, so a failure clearing doesn't rebuild the rows below it.
            for (final a in all.where((a) => a.bundled))
              Column(key: ValueKey('built-in ${a.id}'), crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min, children: [
                a.locked ? _LockedRow(a) : _switchRow(a),
                if (_toggleError case (:final addon, :final on, :final error) when addon == a)
                  FlickNotice(
                    layout: NoticeLayout.inline,
                    glyph: LedgerGlyph.source,
                    sentence: friendlyNotice(error).sentence,
                    cause: friendlyNotice(error).cause,
                    actions: [FlickButton('Retry', onPressed: () => _toggle(a, on))],
                  ),
              ]),
          ],
        );
      },
    ));
  }

  Widget _switchRow(Addon a) {
    final on = _pending[a.id] ?? addons.isEnabled(a);
    return ToggleRow(title: a.name, subtitle: a.capability, on: on, onTap: () => _toggle(a, !on));
  }

  Widget _form() => Padding(
    padding: const EdgeInsets.symmetric(horizontal: FlickTokens.pageGutter),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          label: 'Addon link',
          child: TvControl(child: TextField(
            controller: _url,
            focusNode: _field,
            readOnly: _busy,
            keyboardType: TextInputType.url,
            autocorrect: false,
            enableSuggestions: false,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _busy ? null : _add(),
            decoration: InputDecoration(
              hintText: 'https://…/manifest.json',
              suffixIcon: context.tv ? null : FlickButton.icon(Icons.content_paste_rounded,
                label: 'Paste link', tooltip: 'Paste link', onPressed: _busy ? null : _paste),
            ),
          )),
        ),
        const SizedBox(height: 4),
        Semantics(
          liveRegion: _error != null,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_error != null) ...[
                const LedgerGlyphIcon(LedgerGlyph.source, size: 16),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: Text(
                  _error ?? 'Paste a stremio:// or manifest link',
                  style: FlickText.metadata.copyWith(
                    color: _error != null ? FlickTokens.danger : FlickTokens.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        FlickButton(
          'Add source',
          kind: FlickButtonKind.primary,
          busy: _busy,
          busyLabel: 'Checking link',
          onPressed: _add,
        ),
      ],
    ),
  );
}

class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(FlickTokens.pageGutter, 0, FlickTokens.pageGutter, 4),
    child: Semantics(
      header: true,
      child: Text(text, style: (context.tv ? FlickTv.railHeading : FlickText.smallLabel).copyWith(color: FlickTokens.textSecondary)),
    ),
  );
}

/// Room inside a scrolling panel. On TV the sides leave space for the focus ring, which a list would clip.
EdgeInsets panelPadding(BuildContext context) => context.tv
    ? const EdgeInsets.all(FlickTv.gridPad)
    : EdgeInsets.fromLTRB(0, 8, 0, 8 + MediaQuery.paddingOf(context).bottom);

/// Opens and closes in place: it fades while its space grows or shrinks, and under reduced motion comes and goes at
/// once. One slot either way, so the rows after it keep their state. [alignment] is the edge that stays put inside the
/// changing space: the top for a row opening downward, which also makes a bar at the foot of a column sink away.
class Unfold extends StatelessWidget {
  const Unfold({required this.open, required this.child, this.alignment = Alignment.topLeft, super.key});
  final bool open;
  final Widget child;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final row = AnimatedSwitcher(
      // AnimatedSwitcher keeps its fade under reduced motion unless the duration itself is zero.
      duration: still ? Duration.zero : FlickTokens.stateDuration,
      // The outgoing child takes no space, so the space closes as it fades.
      layoutBuilder: (current, previous) => Stack(alignment: alignment, children: [
        for (final row in previous) Positioned(left: 0, right: 0, top: 0, child: row),
        ?current,
      ]),
      child: open ? KeyedSubtree(key: const ValueKey('open'), child: child) : const SizedBox.shrink(),
    );
    // A zero-length AnimatedSize asserts on a resize, so reduced motion leaves it out.
    return still ? row : AnimatedSize(duration: FlickTokens.stateDuration, curve: FlickTokens.curveIn, alignment: alignment, child: row);
  }
}

/// How far Material's chevron glyph sits inside its 24 dp box (its path ends at x 16).
const rowEdgeInset = 8.0;

/// A whole-row switch: one target, with the state in words as well as on the switch.
class ToggleRow extends StatelessWidget {
  const ToggleRow({required this.title, this.subtitle, required this.on, required this.onTap, super.key});
  final String title;
  final String? subtitle;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: FocusFrame.button(compact: false, onActivate: onTap,  // stock:allow row
      child: LedgerRow(title: title, subtitle: subtitle, trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        // The switch already speaks its state. The words cross-fade in the thumb's time.
        ExcludeSemantics(child: AnimatedSwitcher(
          duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : FlickTokens.stateDuration,
          switchInCurve: FlickTokens.curveIn,
          // Right-aligned, so On and Off end where the switch begins while the wider word fades.
          layoutBuilder: (current, previous) => Stack(alignment: Alignment.centerRight, children: [...previous, ?current]),
          child: Text(on ? 'On' : 'Off', key: ValueKey(on),
            style: (context.tv ? FlickTv.meta : FlickText.metadata).copyWith(color: on ? FlickTokens.textPrimary : FlickTokens.textSecondary)),
        )),
        LedgerSwitch(on),
      ])),
    ),
  );
}

/// A flat 64dp ledger row: name over supporting text, a 48dp control at the right.
class LedgerRow extends StatelessWidget {
  const LedgerRow({required this.title, this.subtitle, this.detail, this.leading, this.trailing, this.crossfade = false, super.key});
  final String title;
  final String? subtitle;

  /// In place of [subtitle], for something other than text, such as a loading skeleton.
  final Widget? detail;
  final Widget? leading, trailing;

  /// Crossfades a changing subtitle (a status line) over `stateDuration`; instant under reduced motion.
  final bool crossfade;

  @override
  Widget build(BuildContext context) => Container(
    constraints: BoxConstraints(minHeight: context.tv && !device.desktop ? 80 : 64),
    padding: EdgeInsets.fromLTRB(FlickTokens.pageGutter, context.tv && !device.desktop ? 12 : 8, FlickTokens.pageGutter, context.tv && !device.desktop ? 12 : 8),
    decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: FlickTokens.outline))),
    child: Row(
      children: [
        if (leading != null) ...[leading!, const SizedBox(width: 12)],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(title, maxLines: 2, overflow: TextOverflow.ellipsis,
                style: (context.tv ? FlickTv.card : FlickText.cardTitle).copyWith(color: FlickTokens.textPrimary)),
              if (detail != null)
                detail!
              else if (subtitle != null)
                if (crossfade)
                  AnimatedSwitcher(
                    duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : FlickTokens.stateDuration,
                    switchInCurve: FlickTokens.curveIn,
                    // Old line laid over the new one, so the row resizes once rather than twice.
                    layoutBuilder: (current, previous) => Stack(alignment: Alignment.topLeft, children: [...previous, ?current]),
                    child: Text(subtitle!, key: ValueKey(subtitle),
                      style: (context.tv ? FlickTv.body : FlickText.metadata).copyWith(color: FlickTokens.textSecondary)),
                  )
                else
                  Text(subtitle!, style: (context.tv ? FlickTv.body : FlickText.metadata).copyWith(color: FlickTokens.textSecondary)),
            ],
          ),
        ),
        if (trailing != null) ...[const SizedBox(width: 12), trailing!],
      ],
    ),
  );
}

class _LockedRow extends StatelessWidget {
  const _LockedRow(this.addon);
  final Addon addon;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    label: '${addon.name}. Built-in, always enabled. ${addon.capability}',
    excludeSemantics: true,
    child: LedgerRow(
      title: addon.name,
      subtitle: addon.capability,
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        Text('Always on', style: (context.tv ? FlickTv.meta : FlickText.metadata).copyWith(color: FlickTokens.textSecondary)),
        const SizedBox.square(
          dimension: FlickTokens.minTouchTarget,
          child: Icon(Icons.lock_outline, size: 20, color: FlickTokens.textSecondary),
        ),
      ]),
    ),
  );
}

class _UndoRow extends StatelessWidget {
  const _UndoRow(this.addon, {super.key, required this.onUndo});
  final Addon addon;
  final VoidCallback onUndo;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: LedgerRow(
      leading: const ExcludeSemantics(child: Icon(Icons.delete_outline, color: FlickTokens.textSecondary)),
      title: '${addon.name} removed',
      subtitle: 'Undo to put it back',
      trailing: FlickButton(
        'Undo',
        kind: FlickButtonKind.quiet,
        semanticsLabel: 'Undo removing ${addon.name}',
        onPressed: onUndo,
      ),
    ),
  );
}

/// 40×24 stadium switch in a 48dp box. Visual only: the row owns the tap.
class LedgerSwitch extends StatelessWidget {
  const LedgerSwitch(this.on, {super.key});
  final bool on;

  @override
  Widget build(BuildContext context) {
    final d = MediaQuery.disableAnimationsOf(context) ? Duration.zero : FlickTokens.stateDuration;
    return Semantics(
      toggled: on,
      child: SizedBox.square(
        dimension: FlickTokens.minTouchTarget,
        // Right of its box, on the column's one right edge with the chevrons and the stepper.
        child: Align(
          alignment: Alignment.centerRight,
          child: AnimatedContainer(
            duration: d,
            curve: FlickTokens.curveIn,
            width: 40,
            height: 24,
            padding: const EdgeInsets.all(3),
            decoration: ShapeDecoration(
              color: on ? FlickTokens.accent : FlickTokens.surface2,
              shape: StadiumBorder(side: on ? BorderSide.none : const BorderSide(color: FlickTokens.outline)),
            ),
            child: AnimatedAlign(
              duration: d,
              curve: FlickTokens.curveIn,
              alignment: on ? Alignment.centerRight : Alignment.centerLeft,
              child: SizedBox.square(
                dimension: 18,
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    color: on ? FlickTokens.onAccent : FlickTokens.textSecondary,
                    shape: const CircleBorder(),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FadeIn extends StatelessWidget {
  const _FadeIn({super.key, required this.duration, required this.child});
  final Duration duration;
  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: duration == Duration.zero ? 1 : 0, end: 1),
    duration: duration,
    curve: FlickTokens.curveIn,
    builder: (_, t, child) => Opacity(opacity: t, child: child),
    child: child,
  );
}

/// Checks GitHub Releases for a newer Flick, then downloads, verifies and opens the installer.
class UpdateRow extends StatefulWidget {
  const UpdateRow({super.key, this.ota});

  /// A test seam; the app checks Flick's own GitHub releases.
  final FlutterOtaUpdate? ota;

  @override
  State<UpdateRow> createState() => _UpdateRowState();
}

class _UpdateRowState extends State<UpdateRow> {
  late final _ota = widget.ota ?? FlutterOtaUpdate(owner: 'tminus1hisham', repo: 'flick');
  bool _busy = false;
  OtaRelease? _release;
  double? _progress;
  String? _status;

  /// The last attempt's failure, shown as an inline failure with Retry.
  String? _error;

  final _button = FocusNode(debugLabel: 'Update');

  /// The installed version, when the platform can say.
  String? _version;

  @override
  void initState() {
    super.initState();
    _ota.getAppVersion().then((v) {
      if (mounted) setState(() => _version = v);
    }, onError: (Object _) {});
  }

  @override
  void dispose() {
    _button.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() job) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await job();
    } on OtaException catch (e) {
      _error = switch (e.code) {
        'HTTP_ERROR' => "Couldn't reach GitHub, or there is no release yet.",
        'NO_ASSET' => 'The latest release has no APK.',
        'NO_CHECKSUM' => "The release can't be verified, so it was not installed.",
        'CHECKSUM_MISMATCH' => 'The download was corrupt. Try again.',
        'DOWNLOAD_FAILED' => 'The download failed. Check your connection.',
        _ => "Couldn't update. Try again.",
      };
    } catch (_) {
      _error = "Couldn't update. Try again.";
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _progress = null;
        });
      }
    }
  }

  Future<void> _check() => _run(() async {
    final r = await _ota.checkForUpdate();
    _release = r;
    _status = r == null ? "You're on the latest version." : null;
  });

  Future<void> _install() => _run(() async {
    await _ota.downloadAndInstall(
      _release!,
      onProgress: (got, total) {
        if (mounted && total > 0) setState(() => _progress = got / total);
      },
    );
    _status = 'Opening the installer…';
  });

  @override
  Widget build(BuildContext context) {
    final r = _release;
    final installed = _version == null ? null : 'You have $_version';
    final subtitle = _busy && _progress != null
        ? 'Downloading ${(_progress! * 100).round()}%'
        : r != null && _status == null
        ? ['Flick ${r.version} is available', ?installed].join('. ')
        : _status ?? installed ?? 'Get new versions from GitHub';
    final action = r == null ? _check : _install;
    final error = _error;
    return Semantics(
      liveRegion: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LedgerRow(
            title: r == null ? 'Check for updates' : 'Update to ${r.version}',
            subtitle: subtitle,
            // Before a download reports progress there is nothing to count, so the line waits as a skeleton.
            detail: _busy && _progress == null ? Semantics(
              label: r == null ? 'Checking for updates' : 'Starting the download',
              child: const Padding(padding: EdgeInsets.only(top: 6), child: Skeleton(width: 140, height: 12, radius: 4)),
            ) : null,
            // Busy, not disabled: a disabled button gives up focus, and the remote would lose its place.
            trailing: FlickButton(r == null ? 'Check' : 'Install', focusNode: _button, busy: _busy, onPressed: action),
          ),
          if (error != null && !_busy)
            FlickNotice(
              layout: NoticeLayout.inline,
              glyph: LedgerGlyph.source,
              sentence: error,
              actions: [FlickButton('Retry', onPressed: () {
                // Retry leaves with the notice, so focus goes back to the row's own button.
                if (context.tv) _button.requestFocus();
                action();
              })],
            ),
        ],
      ),
    );
  }
}
