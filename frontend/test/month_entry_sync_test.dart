import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shg_portal/database/local_db.dart';
import 'package:shg_portal/models/month_entry.dart';
import 'package:shg_portal/repositories/entry_writer.dart';

MonthEntry entry({double credit = 0}) => MonthEntry(
      localId: 'draft',
      groupId: 1,
      entryMonth: '2026-12-01',
      entryMode: EntryMode.manual,
      toBank: 32850,
      fromBank: 2570,
      bankInterestReceived: credit,
      createdAt: DateTime(2026, 12),
      updatedAt: DateTime(2026, 12),
    );

void main() {
  test(
      'keeps pending draft while downloading, then adopts a matching save once',
      () async {
    final db = LocalDb.withExecutor(NativeDatabase.memory());
    addTearDown(db.close);
    final draft = entry(credit: 420.25);
    await db.insertEntry(draft);
    final saved = draft.copyWith(
      localId: 'srv_5',
      serverId: 5,
      revision: 1,
      syncStatus: SyncStatus.synced,
    );

    await db.upsertServerEntries([saved]);
    expect((await db.getAllEntries()).single.localId, 'draft');
    expect((await db.getPendingEntries()).single.bankInterestReceived, 420.25);
    expect(EntryConflict(draft, saved).identical, isTrue);
    expect(
      EntryConflict(draft.copyWith(savingsCollected: 1), saved).identical,
      isFalse,
    );

    await db.acceptSyncedEntry(draft, saved);
    await db.upsertServerEntries(
        [saved.copyWith(bankInterestReceived: 500, revision: 2)]);
    final result = (await db.getAllEntries()).single;
    expect(result.localId, 'draft');
    expect(result.serverId, 5);
    expect(result.revision, 2);
    expect(result.bankInterestReceived, 500);
    expect(await db.getPendingEntries(), isEmpty);
  });

  test('migrates a version one pending entry without changing its IDs',
      () async {
    final db = LocalDb.withExecutor(NativeDatabase.memory(setup: (raw) {
      raw.execute('''
        CREATE TABLE month_entries (
          local_id TEXT NOT NULL PRIMARY KEY, server_id INTEGER,
          group_id INTEGER NOT NULL, entry_month TEXT NOT NULL,
          entry_mode TEXT NOT NULL, savings_collected REAL NOT NULL,
          internal_loan_principal_disbursed REAL NOT NULL,
          internal_loan_interest_collected REAL NOT NULL, to_bank REAL NOT NULL,
          from_bank REAL NOT NULL, sofa_loan_disbursed REAL NOT NULL,
          sofa_loan_repayment REAL NOT NULL, sofa_loan_interest_collected REAL NOT NULL,
          notes TEXT, warning_flags TEXT NOT NULL, sync_status TEXT NOT NULL,
          created_at TEXT NOT NULL, updated_at TEXT NOT NULL
        )
      ''');
      raw.execute('''
        INSERT INTO month_entries VALUES (
          'v1-draft', 7, 1, '2026-12-01', 'manual', 2250, 0, 0, 32850, 2570,
          0, 0, 0, NULL, '[]', 'pending_sync', '2026-12-01', '2026-12-01'
        )
      ''');
      raw.execute('PRAGMA user_version = 1');
    }));
    addTearDown(db.close);
    final draft = (await db.getPendingEntries()).single;
    expect(draft.localId, 'v1-draft');
    expect(draft.serverId, 7);
    expect(draft.bankInterestReceived, 0);
    expect(draft.revision, isNull);
    expect(draft.toBank - draft.fromBank, 30280);
  });
}
