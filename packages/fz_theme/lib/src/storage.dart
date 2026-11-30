import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:fz_log/fz_log.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Directory Hive was initialised on, or `null` when [initHive] delegated to
/// `Hive.initFlutter` (web and mobile, where the app documents directory is
/// private to the app). Consumers derive their own data directories from it.
String? hiveHomePath;

/// The Documents folder [resolveHivePath] was asked to leave, when it was
/// asked at all. Used to drop the failure marker where the next launch reads
/// it.
String? _legacyHivePath;

/// Marker written in [hiveHomePath] once the data was moved out of Documents.
/// Keeps the choice stable: the app never falls back to the old folder if the
/// sync client is turned off later.
const _migratedMarker = '.migrated';

/// Marker written next to a settings box whose file was closed by a failed
/// compaction. The next launch moves the data and copies it once.
const _brokenMarker = 'hive_storage_broken';

/// Roots of the clients that redirect or watch the Documents folder.
const _syncRootNames = <String>[
  'Dropbox',
  'My Drive',
  'Google Drive',
  'GoogleDrive',
  'iCloudDrive',
  'Nextcloud',
  'ownCloud',
  'Box',
  'Box Sync',
  'pCloudDrive',
];

/// True when [putSettings] already reported that the settings box is unusable.
bool _settingsFailureLogged = false;

/// Returns the directory Hive must use, or `null` to let `Hive.initFlutter`
/// pick it.
///
/// Hive compacts by writing `<box>.hivec` next to the box and renaming it over
/// the box file. Sync clients (OneDrive Known Folder Move and friends) and
/// antivirus hold that file open, the rename fails with `errno 5`, Hive closes
/// the box backend and every later write throws `File closed` for the rest of
/// the session. Documents is the folder they watch, so when it looks synced —
/// or when a previous session already died there — the data moves to the
/// per-user application folder and is copied over once.
Future<String?> resolveHivePath(String? subdir) async {
  if (kIsWeb || Platform.isAndroid || Platform.isIOS) return null;
  // Resolved, not just read: iCloud's "Desktop & Documents" leaves ~/Documents
  // as a symlink into the CloudDocs container.
  final String documentsPath = await _resolvedPath(await getApplicationDocumentsDirectory());
  final String legacyPath = p.join(documentsPath, subdir);
  _legacyHivePath = legacyPath;
  final String safePath = p.join(await _safeRootPath(), subdir);
  final bool migrated = await File(p.join(safePath, _migratedMarker)).exists();
  final bool relocate =
      migrated || isSyncedDocuments(documentsPath) || await File(p.join(legacyPath, _brokenMarker)).exists();
  if (!relocate) return legacyPath;
  // A failed copy must not start the app on a half-migrated (or empty)
  // settings box: stay on the old folder this session and retry next launch.
  if (!migrated && !await _migrate(legacyPath, safePath)) return legacyPath;
  return safePath;
}

/// True when [documentsPath] sits in a folder a sync client can lock.
///
/// [environment] defaults to [Platform.environment] and exists to keep this
/// testable off-device.
bool isSyncedDocuments(String documentsPath, {Map<String, String>? environment}) {
  final Map<String, String> env = environment ?? Platform.environment;
  final String normalizedDocuments = _normalizePath(documentsPath);
  // \\server\share — a redirected folder, which locks files like a sync client does.
  if (normalizedDocuments.startsWith('//')) return true;
  // macOS "Desktop & Documents" in iCloud: Documents is not ~/Documents but a
  // folder inside the CloudDocs container.
  if (normalizedDocuments.contains('/library/mobile documents/com~apple~clouddocs/')) return true;
  final List<String> roots = <String>[
    for (final key in const <String>['OneDrive', 'OneDriveConsumer', 'OneDriveCommercial', 'Dropbox', 'GoogleDrive'])
      if (env[key] != null) env[key]!,
  ];
  final String? home = env['USERPROFILE'] ?? env['HOME'];
  if (home != null) {
    for (final String name in _syncRootNames) {
      roots.add(p.join(home, name));
    }
  }
  for (final String root in roots) {
    final String normalizedRoot = _normalizePath(root);
    if (normalizedRoot.isEmpty) continue;
    if (normalizedDocuments == normalizedRoot || normalizedDocuments.startsWith('$normalizedRoot/')) {
      return true;
    }
  }
  return false;
}

/// Writes to the settings box, surviving a box whose backend was closed by a
/// failed compaction (see [resolveHivePath]). Returns `false` when the values
/// could not be persisted.
Future<bool> putSettings(Map<dynamic, dynamic> values) async {
  try {
    await Hive.box<dynamic>('settings').putAll(values);
    return true;
  } catch (e, st) {
    // `File closed` comes from the backend Hive abandoned, `Box has already
    // been closed` from a box closed at the Hive level; both mean the same. A
    // missing box or any other error is a real bug and must not be hidden.
    final bool abandonedBox = e is FileSystemException || (e is HiveError && e.message.contains('closed'));
    if (!abandonedBox) rethrow;
    await _markHiveStorageBroken();
    if (!_settingsFailureLogged) {
      _settingsFailureLogged = true;
      log(
        LgLvl.warning,
        'Could not write to the settings box, its file was closed by a failed compaction',
        e: e,
        st: st,
      );
    }
    return false;
  }
}

/// Marks the current folder as broken so the next launch moves the data out of
/// it once. The write is a plain file: the box is unusable, not the folder.
Future<void> _markHiveStorageBroken() async {
  // Already out of Documents: a failure here cannot be fixed by relocating.
  final String? directory = _legacyHivePath;
  if (directory == null || hiveHomePath != directory) return;
  try {
    final File marker = File(p.join(directory, _brokenMarker));
    if (await marker.exists()) return;
    await marker.create(recursive: true);
  } catch (_) {
    // the folder is locked harder than the box; the warning in putSettings is
    // all that is left
  }
}

/// LocalAppData on Windows: Roaming can be redirected on domain machines, and
/// OneDrive syncs Documents, not AppData. path_provider calls it the cache
/// directory, but it is the app's private LocalAppData tree, not a cache the
/// OS is allowed to purge.
Future<String> _safeRootPath() async {
  if (Platform.isWindows) return (await getApplicationCacheDirectory()).path;
  return (await getApplicationSupportDirectory()).path;
}

/// Copies the boxes out of [legacyPath] and marks [safePath] as their new home.
///
/// Returns `false` when `settings.hive` could not be copied: the caller keeps
/// using the old folder for this session instead of booting on an empty
/// settings box, and the copy is retried on the next launch.
Future<bool> _migrate(String legacyPath, String safePath) async {
  try {
    final Directory legacyDir = Directory(legacyPath);
    if (await legacyDir.exists() && !await _copyDirectory(legacyDir, Directory(safePath))) {
      log(
        LgLvl.warning,
        'Could not copy the settings box out of $legacyPath, staying there and retrying on next launch',
      );
      return false;
    }
    // Only marked after a complete copy: a failed one is retried next launch
    // instead of leaving the app on a half-copied settings box.
    await File(p.join(safePath, _migratedMarker)).create(recursive: true);
    log(LgLvl.info, 'Moved Hive data out of the synced folder: $legacyPath -> $safePath');
    return true;
  } catch (e, st) {
    log(
      LgLvl.error,
      'Could not move Hive data out of $legacyPath, staying there and retrying on next launch',
      e: e,
      st: st,
    );
    return false;
  }
}

/// Best-effort copy; only a failed `settings.hive` makes it return `false`.
Future<bool> _copyDirectory(Directory source, Directory destination) async {
  await destination.create(recursive: true);
  bool settingsCopied = true;
  await for (final FileSystemEntity entity in source.list(followLinks: false)) {
    final String name = p.basename(entity.path);
    // .hivec is the half-written compaction Hive renames over the box, the
    // lock is recreated on open, the tmp of an interrupted copy is worthless
    // and the failure marker must not travel.
    if (name.endsWith('.hivec') || name.endsWith('.lock') || name.endsWith('.tmp') || name == _brokenMarker) {
      continue;
    }
    if (entity is File) {
      final String target = p.join(destination.path, name);
      try {
        // Copied through a tmp file: a half-written settings box would open as
        // an empty one and log the user out.
        await entity.copy('$target.tmp');
        await File('$target.tmp').rename(target);
      } catch (e, st) {
        if (name.startsWith('settings.hive')) settingsCopied = false;
        log(LgLvl.warning, 'Could not copy $name out of ${source.path}', e: e, st: st);
      }
    } else if (entity is Directory) {
      if (!await _copyDirectory(entity, Directory(p.join(destination.path, name)))) settingsCopied = false;
    }
  }
  return settingsCopied;
}

Future<String> _resolvedPath(Directory directory) async {
  try {
    return await directory.resolveSymbolicLinks();
  } catch (_) {
    return directory.path;
  }
}

String _normalizePath(String path) => path.replaceAll(r'\', '/').replaceAll(RegExp(r'/+$'), '').toLowerCase();
