import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:monei/auto_backup.dart';

void main() {
  test('auto backup naming', () {
    expect(autoBackupFileName(DateTime(2026, 12, 14)),
        'xpense-auto-backup-2026-12-14.isar');
    expect(autoBackupFileName(DateTime(2027, 1, 5)),
        'xpense-auto-backup-2027-01-05.isar');
    expect(isAutoBackupFileName('xpense-auto-backup-2026-12-14.isar'), isTrue);
    expect(isAutoBackupFileName('xpense-backup-14_Dec_2026.isar'), isFalse);
    expect(isAutoBackupFileName('xpense-auto-backup-2026-12-14.isar.tmp'),
        isFalse);
  });

  test('next/last 11:55 PM slot', () {
    final morning = DateTime(2026, 12, 14, 9, 0);
    expect(nextAutoBackupTime(morning), DateTime(2026, 12, 14, 23, 55));
    expect(lastAutoBackupSlot(morning), DateTime(2026, 12, 13, 23, 55));
    final night = DateTime(2026, 12, 14, 23, 56);
    expect(nextAutoBackupTime(night), DateTime(2026, 12, 15, 23, 55));
    expect(lastAutoBackupSlot(night), DateTime(2026, 12, 14, 23, 55));
    final exact = DateTime(2026, 12, 14, 23, 55);
    expect(nextAutoBackupTime(exact), DateTime(2026, 12, 15, 23, 55));
    expect(lastAutoBackupSlot(exact), exact);
  });

  test('catch-up due rule', () {
    final now = DateTime(2026, 12, 14, 9, 0); // last slot Dec 13 23:55
    expect(autoBackupDue(null, now), isTrue);
    expect(autoBackupDue(DateTime(2026, 12, 13, 23, 55), now), isFalse);
    expect(autoBackupDue(DateTime(2026, 12, 13, 23, 54), now), isTrue);
    expect(autoBackupDue(DateTime(2026, 12, 14, 8, 0), now), isFalse);
  });

  test('perform keeps every daily backup, nothing auto-deleted', () async {
    final tmp = await Directory.systemTemp.createTemp('xpense-autobk');
    addTearDown(() => tmp.delete(recursive: true));
    final db = File('${tmp.path}/xpense-db.isar')
      ..writeAsStringSync('db-bytes');
    final dest = Directory('${tmp.path}/Xpense backups');
    // 9 existing daily backups Dec 1..9 plus an unrelated file.
    await dest.create(recursive: true);
    for (var d = 1; d <= 9; d++) {
      File('${dest.path}/${autoBackupFileName(DateTime(2026, 12, d))}')
          .writeAsStringSync('old$d');
    }
    File('${dest.path}/keep-me.txt').writeAsStringSync('x');

    final written = await performAutoBackup(
        dbFile: db, destDir: dest, now: DateTime(2026, 12, 14, 23, 55));
    expect(written.path, endsWith('xpense-auto-backup-2026-12-14.isar'));
    expect(await written.readAsString(), 'db-bytes');

    final names = dest
        .listSync()
        .map((e) => e.uri.pathSegments.last)
        .toList()
      ..sort();
    // All 9 old backups + the new one remain; nothing is pruned.
    expect(names, [
      'keep-me.txt',
      'xpense-auto-backup-2026-12-01.isar',
      'xpense-auto-backup-2026-12-02.isar',
      'xpense-auto-backup-2026-12-03.isar',
      'xpense-auto-backup-2026-12-04.isar',
      'xpense-auto-backup-2026-12-05.isar',
      'xpense-auto-backup-2026-12-06.isar',
      'xpense-auto-backup-2026-12-07.isar',
      'xpense-auto-backup-2026-12-08.isar',
      'xpense-auto-backup-2026-12-09.isar',
      'xpense-auto-backup-2026-12-14.isar',
    ]);
  });
}
