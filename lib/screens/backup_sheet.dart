import 'package:flutter/material.dart';

import '../backup.dart';
import '../kit/focus.dart';
import '../theme.dart';

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// "6 Nov 2026".
String backupDate(DateTime date) => '${date.day} ${_months[date.month - 1]} ${date.year}';

/// The restore decision: what the file holds, what it replaces. Spec: design/backup.md.
class BackupSheet extends StatelessWidget {
  const BackupSheet({required this.summary, required this.onRestore, super.key});
  final BackupSummary summary;
  final VoidCallback onRestore;

  @override
  Widget build(BuildContext context) {
    final s = summary;
    final created = s.created;
    return _Sheet(
      heading: 'Restore this backup?',
      lead: created == null ? null : 'Made ${backupDate(created)}',
      body: [
        for (final (label, count) in [('My List', s.myList), ('Favourites', s.favourites), ('Likes', s.likes),
            ('Continue Watching', s.history), ('Queue', s.queue)])
          if (count > 0) _Fact(label, count: count),
        if (s.sources.isNotEmpty) _Fact('Sources you added', count: s.sources.length, detail: s.sources.join(', ')),
        const _Fact('Settings'),
      ],
      note: s.sourcesLeftOut
          ? "Replaces what's here. Downloads and your added sources stay as they are."
          : "Replaces what's here. Downloads stay as they are.",
      actions: [('Cancel', () => Navigator.pop(context), false), ('Restore', onRestore, true)],
      focusLast: true,
    );
  }
}

/// Whether a backup carries the added sources, whose links can hold private keys. Pops true for Include, false
/// for Leave out; a dismissal pops null.
class BackupSourcesSheet extends StatelessWidget {
  const BackupSourcesSheet({required this.sources, super.key});
  final List<String> sources;

  @override
  Widget build(BuildContext context) => _Sheet(
    heading: 'Include your added sources?',
    lead: 'Their links can contain private keys. Anyone with this file can use them.',
    body: [_Fact(sources.length == 1 ? 'Source you added' : 'Sources you added', count: sources.length, detail: sources.join(', '))],
    // Neither answer is wrong, so neither button leads.
    actions: [('Leave out', () => Navigator.pop(context, false), false), ('Include', () => Navigator.pop(context, true), false)],
    focusLast: false,
  );
}

class _Sheet extends StatelessWidget {
  const _Sheet({required this.heading, this.lead, required this.body, this.note, required this.actions, required this.focusLast});
  final String heading;
  final String? lead, note;
  final List<Widget> body;
  final List<(String, VoidCallback, bool)> actions;

  /// On TV, which action starts focused: the last (Restore, the choice just made by picking a file) or the first.
  final bool focusLast;

  @override
  Widget build(BuildContext context) {
    final tv = context.tv;
    final secondary = (tv ? FlickTv.body : FlickText.body).copyWith(color: FlickTokens.textSecondary);
    return InitialFocus(child: SingleChildScrollView(child: Padding(
      padding: const EdgeInsets.fromLTRB(FlickTokens.pageGutter, 0, FlickTokens.pageGutter, FlickTokens.pageGutter),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          // The house slash leads the heading, as on every Flick decision surface.
          const ExcludeSemantics(child: SlashMarker()),
          const SizedBox(width: FlickTokens.railGap),
          Expanded(child: Semantics(header: true,
            child: Text(heading, style: tv ? FlickTv.railHeading : FlickText.railHeading))),
        ]),
        if (lead != null) ...[
          const SizedBox(height: FlickTokens.grid * 2),
          Text(lead!, style: secondary),
        ],
        const SizedBox(height: FlickTokens.railGap),
        const Divider(height: 1, thickness: 1, color: FlickTokens.outline),
        ...body,
        if (note != null) ...[
          const SizedBox(height: FlickTokens.railGap),
          Text(note!, style: secondary),
        ],
        const SizedBox(height: FlickTokens.sectionGap),
        Row(children: [
          for (final (i, (label, onPressed, primary)) in actions.indexed) ...[
            if (i > 0) const SizedBox(width: FlickTokens.railGap),
            Expanded(child: tv
              ? TvActionButton(label, onActivate: onPressed, primary: primary, autofocus: focusLast == (i == actions.length - 1))
              : primary
                  ? FilledButton(onPressed: onPressed, style: _phoneButton, child: Text(label))
                  : OutlinedButton(onPressed: onPressed, style: _phoneButton, child: Text(label))),
          ],
        ]),
      ]),
    )));
  }
}

final _phoneButton = ButtonStyle(minimumSize: WidgetStateProperty.all(const Size(FlickTokens.minTouchTarget, FlickTokens.minTouchTarget)));

/// A ledger line: label left, count right in tabular figures, optional detail beneath. Spoken as one phrase.
class _Fact extends StatelessWidget {
  const _Fact(this.label, {this.count, this.detail});
  final String label;
  final int? count;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final tv = context.tv;
    final count = this.count, detail = this.detail;
    return Semantics(
      container: true,
      excludeSemantics: true,
      label: [label, ?count?.toString(), ?detail].join(', '),
      child: Container(
        constraints: BoxConstraints(minHeight: tv ? 56 : FlickTokens.minTouchTarget),
        padding: const EdgeInsets.symmetric(vertical: FlickTokens.grid * 2),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: FlickTokens.outline))),
        child: Column(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: Text(label, style: (tv ? FlickTv.body : FlickText.button).copyWith(color: FlickTokens.textPrimary))),
            if (count != null) Text('$count', style: monoStyle.copyWith(color: FlickTokens.textPrimary, fontSize: tv ? 18 : 14)),
          ]),
          if (detail != null)
            Text(detail, maxLines: 2, overflow: TextOverflow.ellipsis,
              style: (tv ? FlickTv.meta : FlickText.metadata).copyWith(color: FlickTokens.textSecondary)),
        ]),
      ),
    );
  }
}
