import 'dart:convert';
import 'dart:io';

import 'package:flutter_ota_update/flutter_ota_update.dart';

import 'history.dart';
import 'net_speed.dart';
import 'state.dart';
import 'torrent.dart';

/// The installed version; a seam for tests. Android asks the package manager; Windows reads the exe's file version,
/// which the build takes from pubspec.yaml. Elsewhere the report states it is unknown.
Future<String> Function() appVersion = () async {
  if (!Platform.isWindows) return FlutterOtaUpdate(owner: 'tminus1hisham', repo: 'flick').getAppVersion();
  final exe = Platform.resolvedExecutable.replaceAll("'", "''");
  final r = await Process.run('powershell', ['-NoProfile', '-Command', "(Get-Item -LiteralPath '$exe').VersionInfo.ProductVersion"])
      .timeout(const Duration(seconds: 10));
  final v = (r.stdout as String).trim();
  if (r.exitCode != 0 || v.isEmpty) throw StateError('No version');
  return v;
};

/// Where the Windows release supervisor writes `flick.log` (windows/runner/supervisor.cpp); a seam for tests.
Directory? Function() diagnosticsLogDir = () {
  final appData = Platform.environment['APPDATA'];
  return Platform.isWindows && appData != null ? Directory([appData, 'dev.local', 'flick', 'logs'].join(Platform.pathSeparator)) : null;
};

const currentLogBytes = 200 * 1024, previousLogBytes = 50 * 1024;

/// The last [max] characters, starting at a whole line.
String logTail(String text, int max) {
  if (text.length <= max) return text;
  final cut = text.substring(text.length - max);
  final nl = cut.indexOf('\n');
  return nl < 0 ? cut : cut.substring(nl + 1);
}

// Signed links carry tokens in the query; keep scheme, host and path. Peer addresses are not wanted either.
// ponytail: IPv4 only; add IPv6 if the log ever shows peer addresses in that form.
final _query = RegExp(r'(https?://[^\s?#"<>]+)[?#][^\s"<>]*');
final _ipv4 = RegExp(r'\b\d{1,3}(?:\.\d{1,3}){3}\b');
String redactLog(String text) => text.replaceAllMapped(_query, (m) => m[1]!).replaceAll(_ipv4, '<ip>');

String _host(String base) => Uri.tryParse(base)?.host ?? '';

String _clock(Duration d) {
  final s = d.inSeconds;
  return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
}

/// The plain-text report. Pure: every input is a parameter. [logs] are the raw file texts, null when missing.
String buildReport({
  required String version,
  required String platform,
  required String osVersion,
  required bool tv,
  int? speed,
  required List<({String name, String base})> sources,
  WatchProgress? last,
  String? currentLog,
  String? previousLog,
  required bool logsApply,
}) {
  final b = StringBuffer('Flick diagnostics\n')
    ..writeln('Version: $version')
    ..writeln('Platform: $platform ($osVersion)${tv ? ', TV' : ''}')
    ..writeln('Connection speed: ${speed == null ? 'unknown' : '${(speed / 1024 / 1024).toStringAsFixed(1)} MB/s'}')
    ..writeln('\nEnabled sources:');
  for (final s in sources) {
    b.writeln('- ${s.name} (${_host(s.base)})');
  }
  b.writeln('\nLast played:');
  if (last == null) {
    b.writeln('- nothing yet');
  } else {
    final src = last.source;
    b..writeln('- ${last.title}')
     ..writeln('- id: ${last.videoId}')
     ..writeln('- position: ${_clock(last.position)} of ${_clock(last.duration)}');
    if (src != null) {
      // ResumeSource identities are never URLs: a torrent hash, release group or file locator.
      b.writeln('- source: ${src.kind} ${src.identity}${src.provider == null ? '' : ' via ${src.provider}'}');
    }
  }
  if (logsApply) {
    for (final (name, text, max) in [('flick.log', currentLog, currentLogBytes), ('flick.prev.log', previousLog, previousLogBytes)]) {
      b.writeln('\n--- $name (last ${max ~/ 1024} KB) ---');
      b.writeln(text == null ? 'Not found.' : redactLog(logTail(text, max)));
    }
  }
  return b.toString();
}

Future<String?> _readTail(File f, int max) async {
  if (!await f.exists()) return null;
  final raf = await f.open();
  try {
    final len = await raf.length();
    await raf.setPosition(len > max ? len - max : 0);
    return utf8.decode(await raf.read(max), allowMalformed: true);
  } finally {
    await raf.close();
  }
}

/// Gathers the live inputs and builds the report.
Future<String> diagnosticsReport() async {
  String version;
  try {
    version = await appVersion();
  } catch (_) {
    version = 'unknown';
  }
  final dir = diagnosticsLogDir();
  return buildReport(
    version: version,
    platform: Platform.operatingSystem,
    osVersion: Platform.operatingSystemVersion,
    tv: device.tv,
    speed: connectionSpeed(metered: await networkMetered()),
    sources: [for (final a in addons.active) (name: a.name, base: a.base)],
    last: history.entries.firstOrNull,
    logsApply: dir != null,
    currentLog: dir == null ? null : await _readTail(File('${dir.path}${Platform.pathSeparator}flick.log'), currentLogBytes),
    previousLog: dir == null ? null : await _readTail(File('${dir.path}${Platform.pathSeparator}flick.prev.log'), previousLogBytes),
  );
}
