import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../backup.dart';
import '../kit/focus.dart';
import '../theme.dart';
import '../kit/sheet.dart';
import '../kit/tv_surface.dart';
import '../state.dart';
import 'backup_sheet.dart';
import 'sources.dart';

/// Settings > App: back up to a file and restore from one. Spec: design/backup.md.
class BackupRows extends StatefulWidget {
  /// [onRestored] redraws the Settings panels, which read values only when built.
  const BackupRows({this.onRestored, this.now = DateTime.now, super.key});
  final VoidCallback? onRestored;
  final DateTime Function() now;

  @override
  State<BackupRows> createState() => _BackupRowsState();
}

const _noPicker = "This TV has no file picker, so it can't save or open backup files.";
const _saveFailed = "Couldn't save the backup. Try another location.";
const _readFailed = "Couldn't read that file. Pick it again.";
const _notBackup = "That isn't a Flick backup.";
const _tooNew = 'This backup is from a newer version of Flick. Update Flick, then try again.';
const _tooLarge = "That file is too large to be a Flick backup.";
const _restoreFailed = "Couldn't restore, so nothing changed.";

class _BackupRowsState extends State<BackupRows> {
  String? _saving, _restoring, _saved, _restored;
  ({String message, VoidCallback? retry})? _saveError, _restoreError;
  Map<String, Object>? _undo;

  Future<void> _backUp() async {
    setState(() {
      _saveError = null;
      _saved = null;
    });
    final added = [for (final a in addons.all) if (!a.bundled) a];
    var leaveOut = false;
    if (added.isNotEmpty) {
      final include = await showFlickSheet<bool>(context, (_) => BackupSourcesSheet(sources: [for (final a in added) (a.name, a.base)]));
      if (include == null || !mounted) return;
      leaveOut = !include;
    }
    setState(() => _saving = 'Saving…');
    try {
      final prefs = await SharedPreferences.getInstance();
      final captured = captureBackup(prefs);
      final values = leaveOut ? withoutSources(captured, [for (final a in added) a.base]) : captured;
      final now = widget.now();
      final name = await BackupFiles.save(backupFileName(now), encodeBackup(values, now, sourcesLeftOut: leaveOut));
      if (!mounted) return;
      setState(() => _saved = name == null ? null : leaveOut ? 'Saved $name, without your added sources' : 'Saved $name');
    } on BackupFileException catch (e) {
      _failSave((message: e.error == BackupFileError.noHandler ? _noPicker : _saveFailed, retry: null));
    } catch (_) {
      _failSave((message: _saveFailed, retry: null));
    } finally {
      if (mounted) setState(() => _saving = null);
    }
  }

  void _failSave(({String message, VoidCallback? retry}) error) {
    if (mounted) setState(() => _saveError = error);
  }

  void _failRestore(String message, VoidCallback? retry) {
    if (mounted) setState(() => _restoreError = (message: message, retry: retry));
  }

  Future<void> _pick() async {
    setState(() {
      _restoreError = null;
      _restored = null;
      _undo = null;
      _restoring = 'Reading…';
    });
    final Backup backup;
    try {
      final text = await BackupFiles.open();
      if (text == null) return;
      backup = parseBackup(text);
    } on BackupFileException catch (e) {
      switch (e.error) {
        case BackupFileError.noHandler: _failRestore(_noPicker, null);
        case BackupFileError.tooLarge: _failRestore(_tooLarge, null);
        case BackupFileError.failed: _failRestore(_readFailed, null);
      }
      return;
    } on BackupException catch (e) {
      _failRestore(e.error == BackupError.tooNew ? _tooNew : _notBackup, null);
      return;
    } catch (_) {
      _failRestore(_readFailed, null);
      return;
    } finally {
      if (mounted) setState(() => _restoring = null);
    }
    if (!mounted) return;
    await showFlickSheet<void>(context, (sheet) => BackupSheet(summary: backup.summary, onRestore: () {
      Navigator.pop(sheet);
      _restore(backup);
    }));
  }

  Future<void> _restore(Backup backup) async {
    setState(() {
      _restoreError = null;
      _restoring = 'Restoring…';
    });
    try {
      final before = await applyBackup(backup.values, keepSources: backup.summary.sourcesLeftOut);
      if (!mounted) return;
      if (!context.tv) HapticFeedback.mediumImpact();
      final made = backup.summary.created;
      setState(() {
        _undo = before;
        _restored = made == null ? 'Restored the backup' : 'Restored the ${backupDate(made).replaceFirst(RegExp(r' \d+$'), '')} backup';
      });
      widget.onRestored?.call();
    } catch (_) {
      _failRestore(_restoreFailed, () => _restore(backup));
      widget.onRestored?.call();
    } finally {
      if (mounted) setState(() => _restoring = null);
    }
  }

  Future<void> _undoRestore() async {
    final before = _undo;
    if (before == null) return;
    setState(() {
      _restoreError = null;
      _restoring = 'Restoring…';
    });
    try {
      await applyBackup(before);
      if (!mounted) return;
      setState(() {
        _undo = null;
        _restored = 'Put back what was here before';
      });
      widget.onRestored?.call();
    } catch (_) {
      _failRestore("Couldn't undo. What was restored is still here.", _undoRestore);
      widget.onRestored?.call();
    } finally {
      if (mounted) setState(() => _restoring = null);
    }
  }

  /// Opens and closes rather than pushing the row below in one frame; a zero-length AnimatedSize asserts on a resize,
  /// so reduced motion leaves it out (as Settings' auto-skip row does).
  Widget _failure(({String message, VoidCallback? retry})? error) {
    final retry = error?.retry;
    final line = error == null ? const SizedBox(width: double.infinity) : InlineFailure(
      message: error.message,
      // Without its own Retry, the row's button above is the way to try again.
      semanticLabel: retry == null ? null : '${error.message} Retry available.',
      action: retry == null
          ? const SizedBox.shrink()
          : TvControl(child: TextButton(onPressed: retry, child: const Text('Retry'))),
    );
    return MediaQuery.disableAnimationsOf(context)
        ? line
        : AnimatedSize(duration: FlickTokens.stateDuration, curve: FlickTokens.curveIn, alignment: Alignment.topLeft, child: line);
  }

  Widget _label(String text) => MediaQuery.disableAnimationsOf(context) ? Text(text) : AnimatedSwitcher(
    duration: FlickTokens.stateDuration, switchInCurve: FlickTokens.curveIn, child: Text(text, key: ValueKey(text)));

  @override
  Widget build(BuildContext context) {
    final busy = _saving != null || _restoring != null;
    final undo = _undo != null;
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Semantics(liveRegion: true, child: LedgerRow(
        title: 'Back up to a file',
        subtitle: _saving ?? _saved ?? 'My List, sources, history and settings.',
        crossfade: true,
        trailing: TvControl(child: TextButton(onPressed: busy ? null : _backUp, child: const Text('Back up'))),
      )),
      _failure(_saveError),
      Semantics(liveRegion: true, child: LedgerRow(
        title: 'Restore from a file',
        subtitle: _restoring ?? _restored ?? 'Replaces My List, sources, history and settings here.',
        crossfade: true,
        trailing: TvControl(child: TextButton(
          onPressed: busy ? null : undo ? _undoRestore : _pick,
          child: _label(undo ? 'Undo' : 'Restore'),
        )),
      )),
      _failure(_restoreError),
    ]);
  }
}
