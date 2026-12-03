import 'dart:convert';

import 'package:drift/drift.dart';

import 'connection/native.dart' if (dart.library.html) 'connection/web.dart';

import '../models/group.dart';
import '../models/month_entry.dart';

import '../models/app_user.dart';

part 'local_db.g.dart';

// ---------------------------------------------------------------------------
// Table definitions
// ---------------------------------------------------------------------------

class GroupsTable extends Table {
  @override
  String get tableName => 'groups';

  IntColumn get id => integer()();
  TextColumn get name => text()();
  TextColumn get villageName => text().named('village_name')();
  TextColumn get code => text()();
  BoolColumn get isActive => boolean().named('is_active').withDefault(const Constant(true))();

  @override
  Set<Column> get primaryKey => {id};
}

class UserCacheTable extends Table {
  @override
  String get tableName => 'user_cache';

  TextColumn get userId => text().named('user_id')();
  TextColumn get passwordHash => text().named('password_hash')();
  TextColumn get name => text()();
  TextColumn get role => text()();

  @override
  Set<Column> get primaryKey => {userId};
}

class MonthEntriesTable extends Table {
  @override
  String get tableName => 'month_entries';

  // UUID generated on device — primary key
  TextColumn get localId => text().named('local_id')();
  IntColumn get serverId => integer().named('server_id').nullable()();
  IntColumn get groupId => integer().named('group_id')();
  TextColumn get entryMonth => text().named('entry_month')();
  TextColumn get entryMode => text().named('entry_mode').withDefault(const Constant('manual'))();
  RealColumn get savingsCollected =>
      real().named('savings_collected').withDefault(const Constant(0))();
  RealColumn get internalLoanPrincipalDisbursed =>
      real().named('internal_loan_principal_disbursed').withDefault(const Constant(0))();
  RealColumn get internalLoanInterestCollected =>
      real().named('internal_loan_interest_collected').withDefault(const Constant(0))();
  RealColumn get toBank => real().named('to_bank').withDefault(const Constant(0))();
  RealColumn get fromBank => real().named('from_bank').withDefault(const Constant(0))();
  RealColumn get bankInterestReceived =>
      real().named('bank_interest_received').withDefault(const Constant(0))();
  IntColumn get revision => integer().nullable()();
  RealColumn get sofaLoanDisbursed =>
      real().named('sofa_loan_disbursed').withDefault(const Constant(0))();
  RealColumn get sofaLoanRepayment =>
      real().named('sofa_loan_repayment').withDefault(const Constant(0))();
  RealColumn get sofaLoanInterestCollected =>
      real().named('sofa_loan_interest_collected').withDefault(const Constant(0))();
  TextColumn get notes => text().named('notes').nullable()();
  // Stored as JSON string: '["flag1","flag2"]'
  TextColumn get warningFlags =>
      text().named('warning_flags').withDefault(const Constant('[]'))();
  TextColumn get syncStatus =>
      text().named('sync_status').withDefault(const Constant('pending_sync'))();
  TextColumn get createdAt => text().named('created_at')();
  TextColumn get updatedAt => text().named('updated_at')();

  @override
  Set<Column> get primaryKey => {localId};
}

// ---------------------------------------------------------------------------
// Database class
// ---------------------------------------------------------------------------

@DriftDatabase(tables: [UserCacheTable, GroupsTable, MonthEntriesTable])
class LocalDb extends _$LocalDb {
  LocalDb() : super(openConnection());
  LocalDb.withExecutor(QueryExecutor executor) : super(executor);

  @override
  int get schemaVersion => 2;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onUpgrade: (migrator, from, to) async {
          if (from < 2) {
            await transaction(() async {
              await migrator.addColumn(monthEntriesTable, monthEntriesTable.bankInterestReceived);
              await migrator.addColumn(monthEntriesTable, monthEntriesTable.revision);
            });
          }
        },
      );

  // -- User cache (offline auth) --

  Future<void> upsertUserCache(AppUser user, String passwordHash) async {
    await into(userCacheTable).insertOnConflictUpdate(
      UserCacheTableCompanion.insert(
        userId: user.userId,
        passwordHash: passwordHash,
        name: user.name,
        role: user.role,
      ),
    );
  }

  Future<({String passwordHash, AppUser user})?> getCachedUser(String userId) async {
    final row = await (select(userCacheTable)
          ..where((t) => t.userId.equals(userId)))
        .getSingleOrNull();
    if (row == null) return null;
    return (
      passwordHash: row.passwordHash,
      user: AppUser(userId: row.userId, name: row.name, role: row.role),
    );
  }

  // -- Groups --

  Future<void> upsertGroups(List<Group> groups) async {
    await transaction(() async {
      await delete(groupsTable).go();
      await batch((b) {
        b.insertAll(
          groupsTable,
          groups.map(
            (g) => GroupsTableCompanion.insert(
              id: Value(g.id),
              name: g.name,
              villageName: g.villageName,
              code: g.code,
              isActive: Value(g.isActive),
            ),
          ),
        );
      });
    });
  }

  Future<List<Group>> getGroups() async {
    final rows = await select(groupsTable).get();
    return rows
        .map((r) => Group(
              id: r.id,
              name: r.name,
              villageName: r.villageName,
              code: r.code,
              isActive: r.isActive,
            ))
        .toList();
  }

  // -- Month Entries --

  MonthEntriesTableCompanion _entryValues(MonthEntry entry) =>
      MonthEntriesTableCompanion.insert(
        localId: entry.localId,
        serverId: Value(entry.serverId),
        groupId: entry.groupId,
        entryMonth: entry.entryMonth,
        entryMode: Value(entry.entryMode.name),
        savingsCollected: Value(entry.savingsCollected),
        internalLoanPrincipalDisbursed: Value(entry.internalLoanPrincipalDisbursed),
        internalLoanInterestCollected: Value(entry.internalLoanInterestCollected),
        toBank: Value(entry.toBank),
        fromBank: Value(entry.fromBank),
        bankInterestReceived: Value(entry.bankInterestReceived),
        revision: Value(entry.revision),
        sofaLoanDisbursed: Value(entry.sofaLoanDisbursed),
        sofaLoanRepayment: Value(entry.sofaLoanRepayment),
        sofaLoanInterestCollected: Value(entry.sofaLoanInterestCollected),
        notes: Value(entry.notes),
        warningFlags: Value(jsonEncode(entry.warningFlags)),
        syncStatus: Value(entry.syncStatus == SyncStatus.pendingSync ? 'pending_sync' : 'synced'),
        createdAt: entry.createdAt.toIso8601String(),
        updatedAt: entry.updatedAt.toIso8601String(),
      );

  Future<void> insertEntry(MonthEntry entry) async {
    await transaction(() async {
      final duplicate = await (select(monthEntriesTable)
            ..where((t) => t.groupId.equals(entry.groupId) &
                t.entryMonth.equals(entry.entryMonth)))
          .get();
      if (duplicate.isNotEmpty) {
        throw StateError('This group already has an entry for that month.');
      }
      await into(monthEntriesTable).insert(_entryValues(entry));
    });
  }

  Future<void> acceptSyncedEntry(MonthEntry draft, MonthEntry saved) async {
    await transaction(() async {
      final changed = await (update(monthEntriesTable)
            ..where((t) => t.localId.equals(draft.localId) &
                t.updatedAt.equals(draft.updatedAt.toIso8601String())))
          .write(_entryValues(saved.copyWith(localId: draft.localId)));
      if (changed > 0) {
        await (delete(monthEntriesTable)
              ..where((t) => t.groupId.equals(saved.groupId) &
                  t.entryMonth.equals(saved.entryMonth) &
                  t.localId.equals(draft.localId).not() &
                  t.syncStatus.equals('synced')))
            .go();
      }
    });
  }

  Future<List<MonthEntry>> getAllEntries() async {
    final rows = await select(monthEntriesTable).get();
    rows.sort((a, b) {
      final pending = (b.syncStatus == 'pending_sync' ? 1 : 0)
          .compareTo(a.syncStatus == 'pending_sync' ? 1 : 0);
      return pending != 0 ? pending : b.updatedAt.compareTo(a.updatedAt);
    });
    final visible = <(int, String), MonthEntry>{};
    for (final row in rows) {
      visible.putIfAbsent((row.groupId, row.entryMonth), () => _rowToEntry(row));
    }
    return visible.values.toList();
  }

  Future<List<MonthEntry>> getPendingEntries() async {
    final rows = await (select(monthEntriesTable)
          ..where((t) => t.syncStatus.equals('pending_sync')))
        .get();
    return rows.map(_rowToEntry).toList();
  }

  Future<void> upsertServerEntries(List<MonthEntry> entries) async {
    await transaction(() async {
      final rows = await select(monthEntriesTable).get();
      final byMonth = <(int, String), List<MonthEntriesTableData>>{};
      for (final row in rows) {
        (byMonth[(row.groupId, row.entryMonth)] ??= []).add(row);
      }
      for (final entry in entries) {
        final sameMonth = byMonth[(entry.groupId, entry.entryMonth)] ?? [];
        if (sameMonth.any((row) => row.syncStatus == 'pending_sync')) continue;
        final current = sameMonth.firstOrNull;
        if (current == null || (current.revision ?? 0) <= (entry.revision ?? 0)) {
          await into(monthEntriesTable).insertOnConflictUpdate(
            _entryValues(entry.copyWith(localId: current?.localId)),
          );
        }
      }
    });
  }

  Future<void> updateEntry(MonthEntry entry) async {
    await (update(monthEntriesTable)..where((t) => t.localId.equals(entry.localId))).write(
      MonthEntriesTableCompanion(
        savingsCollected: Value(entry.savingsCollected),
        internalLoanPrincipalDisbursed: Value(entry.internalLoanPrincipalDisbursed),
        internalLoanInterestCollected: Value(entry.internalLoanInterestCollected),
        toBank: Value(entry.toBank),
        fromBank: Value(entry.fromBank),
        bankInterestReceived: Value(entry.bankInterestReceived),
        sofaLoanDisbursed: Value(entry.sofaLoanDisbursed),
        sofaLoanRepayment: Value(entry.sofaLoanRepayment),
        sofaLoanInterestCollected: Value(entry.sofaLoanInterestCollected),
        notes: Value(entry.notes),
        warningFlags: Value(jsonEncode(entry.warningFlags)),
        syncStatus: const Value('pending_sync'),
        updatedAt: Value(DateTime.now().toIso8601String()),
      ),
    );
  }

  MonthEntry _rowToEntry(MonthEntriesTableData r) => MonthEntry(
        localId: r.localId,
        serverId: r.serverId,
        groupId: r.groupId,
        entryMonth: r.entryMonth,
        entryMode: r.entryMode == 'prefill' ? EntryMode.prefill : EntryMode.manual,
        savingsCollected: r.savingsCollected,
        internalLoanPrincipalDisbursed: r.internalLoanPrincipalDisbursed,
        internalLoanInterestCollected: r.internalLoanInterestCollected,
        toBank: r.toBank,
        fromBank: r.fromBank,
        bankInterestReceived: r.bankInterestReceived,
        revision: r.revision,
        sofaLoanDisbursed: r.sofaLoanDisbursed,
        sofaLoanRepayment: r.sofaLoanRepayment,
        sofaLoanInterestCollected: r.sofaLoanInterestCollected,
        notes: r.notes,
        warningFlags: List<String>.from(jsonDecode(r.warningFlags) as List),
        syncStatus: r.syncStatus == 'synced' ? SyncStatus.synced : SyncStatus.pendingSync,
        createdAt: DateTime.parse(r.createdAt),
        updatedAt: DateTime.parse(r.updatedAt),
      );
}

