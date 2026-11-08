import 'package:flutter/material.dart';

import '../backup.dart';
import '../kit/focus.dart';
import '../theme.dart';

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// "6 Nov 2026".
String backupDate(DateTime date) => '${date.day} ${_months[date.month - 1]} ${date.year}';

/// A source link with its configuration hidden: `host/•••••`. The configuration is where keys live.
String maskedLink(String base) {
  final uri = Uri.tryParse(base);
  if (uri == null || uri.host.isEmpty) return '•••••';
  final config = uri.pathSegments.where((s) => s.isNotEmpty && s != 'manifest.json');
  return config.isEmpty ? uri.host : '${uri.host}/•••••';
}

/// The restore decision: what it replaces first, then what the file holds. Spec: design/backup.md.
class BackupSheet extends StatelessWidget {
  const BackupSheet({required this.summary, required this.onRestore, super.key});
  final BackupSummary summary;
  final VoidCallback onRestore;

  @override
  Widget build(BuildContext context) {
    final s = summary;
    final created = s.created;
    final counts = [
      for (final (label, count) in [('My List', s.myList), ('Favourites', s.favourites), ('Likes', s.likes),
          ('Continue Watching', s.history), ('Queue', s.queue), ('Sources', s.sources.length)])
        if (count > 0) (label, count),
    ];
    return _Sheet(
      heading: 'Restore this backup?',
      aside: created == null ? null : (backupDate(created), 'Made ${backupDate(created)}'),
      lead: s.sourcesLeftOut
          ? "Replaces what's here, including your settings. Downloads and your added sources stay as they are."
          : "Replaces what's here, including your settings. Downloads stay as they are.",
      body: [
        if (counts.isEmpty) const _Quiet('Only settings') else _CountGrid(counts),
        if (s.sources.isNotEmpty) _Quiet('Sources you added: ${s.sources.join(', ')}', maxLines: 2),
      ],
      actions: [('Cancel', () => Navigator.pop(context), false), ('Restore', onRestore, true)],
      focusLast: true,
    );
  }
}

/// Whether a backup carries the added sources, whose links can hold private keys. Pops true for Include, false
/// for Leave out; a dismissal pops null. Each link is shown with its key masked, so the risk is seen, not described.
class BackupSourcesSheet extends StatelessWidget {
  const BackupSourcesSheet({required this.sources, super.key});
  final List<(String name, String link)> sources;

  @override
  Widget build(BuildContext context) => _Sheet(
    heading: 'Include your added sources?',
    lead: 'Their links can contain private keys. Anyone with this file can use them.',
    body: [for (final (name, link) in sources) _Source(name, maskedLink(link))],
    // Neither answer is wrong, so neither button leads.
    actions: [('Leave out', () => Navigator.pop(context, false), false), ('Include', () => Navigator.pop(context, true), false)],
    focusLast: false,
  );
}

class _Sheet extends StatelessWidget {
  const _Sheet({required this.heading, this.aside, required this.lead, required this.body, required this.actions, required this.focusLast});
  final String heading;

  /// Shown at the end of the heading line, and what a screen reader hears for it.
  final (String, String)? aside;
  final String lead;
  final List<Widget> body;
  final List<(String, VoidCallback, bool)> actions;

  /// On TV, which action starts focused: the last (Restore, the choice just made by picking a file) or the first.
  final bool focusLast;

  @override
  Widget build(BuildContext context) {
    final tv = context.tv;
    final aside = this.aside;
    const gutter = FlickTokens.pageGutter;
    return InitialFocus(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      // The facts scroll; the actions stay pinned, so the way out and the way on are always on screen.
      Flexible(child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(gutter, tv ? gutter : 0, gutter, 0),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
            // The house slash leads the heading, inline so it stays on the first line when the heading wraps.
            Expanded(child: Semantics(header: true, label: heading, excludeSemantics: true, child: Text.rich(TextSpan(children: [
              const WidgetSpan(alignment: PlaceholderAlignment.middle, child: Padding(
                padding: EdgeInsets.only(right: FlickTokens.railGap), child: SlashMarker())),
              TextSpan(text: heading),
            ]), style: tv ? FlickTv.railHeading : FlickText.railHeading))),
            if (aside != null) ...[
              const SizedBox(width: FlickTokens.railGap),
              Semantics(label: aside.$2, excludeSemantics: true,
                child: Text(aside.$1, style: (tv ? _tvFigures : streamMonoStyle).copyWith(color: FlickTokens.textSecondary))),
            ],
          ]),
          const SizedBox(height: FlickTokens.railGap),
          // The consequence comes before the counts and outranks them: it is what the person is agreeing to.
          Text(lead, style: (tv ? FlickTv.body : FlickText.body).copyWith(color: FlickTokens.textPrimary)),
          const SizedBox(height: FlickTokens.railGap),
          const Divider(height: 1, thickness: 1, color: FlickTokens.outline),
          ...body,
        ]),
      )),
      Padding(
        padding: EdgeInsets.fromLTRB(gutter, FlickTokens.railGap * 2, gutter, tv ? FlickTv.insetV : gutter),
        child: Row(children: [
          for (final (i, (label, onPressed, primary)) in actions.indexed) ...[
            if (i > 0) const SizedBox(width: FlickTokens.railGap),
            Expanded(child: tv
              ? TvActionButton(label, onActivate: onPressed, primary: primary, autofocus: focusLast == (i == actions.length - 1))
              : primary
                  ? FilledButton(onPressed: onPressed, style: _phoneButton, child: Text(label))
                  : OutlinedButton(onPressed: onPressed, style: _phoneButton, child: Text(label))),
          ],
        ]),
      ),
    ]));
  }
}

final _phoneButton = ButtonStyle(minimumSize: WidgetStateProperty.all(const Size(FlickTokens.minTouchTarget, FlickTokens.minTouchTarget)));
final _tvFigures = monoStyle.copyWith(fontSize: FlickTv.meta.fontSize, height: FlickTv.meta.height);

/// What the file holds, as a ledger of figures: the number reads first, the label under it.
class _CountGrid extends StatelessWidget {
  const _CountGrid(this.counts);
  final List<(String, int)> counts;

  @override
  Widget build(BuildContext context) {
    final tv = context.tv;
    final heading = tv ? FlickTv.railHeading : FlickText.railHeading;
    final figure = monoStyle.copyWith(fontSize: heading.fontSize, height: heading.height, color: FlickTokens.textPrimary);
    final label = (tv ? FlickTv.meta : FlickText.metadata).copyWith(color: FlickTokens.textSecondary);
    return LayoutBuilder(builder: (context, constraints) {
      final columns = constraints.maxWidth >= 560 ? 6 : 3;
      final width = constraints.maxWidth / columns;
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: FlickTokens.railGap),
        child: Wrap(runSpacing: FlickTokens.railGap, children: [
          for (final (name, count) in counts)
            Semantics(container: true, excludeSemantics: true, label: '$name, $count', child: SizedBox(width: width,
              child: Padding(
                padding: const EdgeInsets.only(right: FlickTokens.grid * 2),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Text('$count', style: figure),
                  Text(name, style: label),
                ]),
              ))),
        ]),
      );
    });
  }
}

class _Source extends StatelessWidget {
  const _Source(this.name, this.link);
  final String name, link;

  @override
  Widget build(BuildContext context) {
    final tv = context.tv;
    return Semantics(container: true, excludeSemantics: true, label: '$name, link with its key hidden',
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: FlickTokens.railGap),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: FlickTokens.outline))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Text(name, style: (tv ? FlickTv.body : FlickText.body).copyWith(color: FlickTokens.textPrimary, fontWeight: FontWeight.w500)),
          const SizedBox(height: FlickTokens.grid),
          Text(link, maxLines: 1, overflow: TextOverflow.ellipsis,
            style: (tv ? _tvFigures : streamMonoStyle).copyWith(color: FlickTokens.textSecondary)),
        ]),
      ),
    );
  }
}

class _Quiet extends StatelessWidget {
  const _Quiet(this.text, {this.maxLines});
  final String text;
  final int? maxLines;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: FlickTokens.railGap),
    child: Text(text, maxLines: maxLines, overflow: maxLines == null ? null : TextOverflow.ellipsis,
      style: (context.tv ? FlickTv.meta : FlickText.metadata).copyWith(color: FlickTokens.textSecondary)),
  );
}
