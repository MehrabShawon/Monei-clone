import 'dart:io';

/// Local auto backup (v1.0.5, Shawon Dec 14): every day at 11:55 PM the
/// Isar DB file is copied to the app external-files folder
/// (Android/data/com.shawon.xpense/files/Monei backups/). Every daily
/// file is kept indefinitely (Shawon, Dec 14: no auto deletion; he
/// deletes manually if wanted). No cloud/Drive. Scheduling is native
/// (AlarmManager + BroadcastReceiver, see AutoBackup.kt); this file holds
/// the naming/due logic shared by the Dart catch-up path and
/// unit tests. The native receiver mirrors the same rules.

const autoBackupHour = 23;
const autoBackupMinute = 55;

final _autoBackupNameRe =
    RegExp(r'^xpense-auto-backup-(\d{4}-\d{2}-\d{2})\.isar$');

String autoBackupFileName(DateTime day) {
  String two(int v) => v.toString().padLeft(2, '0');
  return 'xpense-auto-backup-${day.year}-${two(day.month)}-${two(day.day)}.isar';
}

bool isAutoBackupFileName(String name) => _autoBackupNameRe.hasMatch(name);

/// Next 11:55 PM strictly after [now].
DateTime nextAutoBackupTime(DateTime now) {
  var t = DateTime(now.year, now.month, now.day, autoBackupHour,
      autoBackupMinute);
  if (!t.isAfter(now)) t = t.add(const Duration(days: 1));
  return t;
}

/// Most recent 11:55 PM at or before [now].
DateTime lastAutoBackupSlot(DateTime now) {
  var t = DateTime(now.year, now.month, now.day, autoBackupHour,
      autoBackupMinute);
  if (t.isAfter(now)) t = t.subtract(const Duration(days: 1));
  return t;
}

/// Catch-up rule: a backup is due when the last successful auto backup
/// predates the most recent 11:55 PM slot (or never happened). This
/// covers the phone being off/asleep or the alarm being deferred.
bool autoBackupDue(DateTime? last, DateTime now) =>
    last == null || last.isBefore(lastAutoBackupSlot(now));

/// Copy [dbFile] into [destDir] with today's auto-backup name.
/// Nothing is ever deleted automatically.
/// Returns the written file.
Future<File> performAutoBackup({
  required File dbFile,
  required Directory destDir,
  required DateTime now,
}) async {
  await destDir.create(recursive: true);
  final dest = File('${destDir.path}/${autoBackupFileName(now)}');
  await dbFile.copy(dest.path);
  return dest;
}
