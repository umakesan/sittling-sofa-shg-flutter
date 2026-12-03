import '../api/api_client.dart';
import '../database/local_db.dart';
import '../database/sync_service.dart';
import '../models/month_entry.dart';
import 'entry_writer.dart';

abstract interface class EntryRepository {
  Future<List<MonthEntry>> getAll();
  Future<MonthEntry> insert(MonthEntry entry);
  Future<MonthEntry> update(MonthEntry entry);
  Future<SyncReport> sync();
  Future<void> resolve(EntryConflict conflict, {required bool keepDraft});
}

// Native: write locally first, sync to server on demand.
class LocalEntryRepository implements EntryRepository {
  LocalEntryRepository({required LocalDb db, required ApiClient api})
      : _db = db,
        _api = api;

  final LocalDb _db;
  final ApiClient _api;

  @override
  Future<List<MonthEntry>> getAll() => _db.getAllEntries();

  @override
  Future<MonthEntry> insert(MonthEntry entry) async {
    await _db.insertEntry(entry);
    return entry;
  }

  @override
  Future<MonthEntry> update(MonthEntry entry) async {
    await _db.updateEntry(entry);
    return entry;
  }

  @override
  Future<SyncReport> sync() => SyncService(db: _db, api: _api).syncPending();

  @override
  Future<void> resolve(EntryConflict conflict, {required bool keepDraft}) async {
    final saved = await EntryWriter(_api).resolve(conflict, keepDraft: keepDraft);
    await _db.acceptSyncedEntry(conflict.draft, saved);
  }
}

// Web: every operation hits the API immediately, no local cache.
class ApiEntryRepository implements EntryRepository {
  ApiEntryRepository({required ApiClient api}) : _api = api;

  final ApiClient _api;

  @override
  Future<List<MonthEntry>> getAll() async {
    final data = await _api.fetchEntries();
    return data.map(MonthEntry.fromServerJson).toList();
  }

  @override
  Future<MonthEntry> insert(MonthEntry entry) => EntryWriter(_api).save(entry);

  @override
  Future<MonthEntry> update(MonthEntry entry) => EntryWriter(_api).save(entry);

  @override
  Future<void> resolve(EntryConflict conflict, {required bool keepDraft}) async {
    await EntryWriter(_api).resolve(conflict, keepDraft: keepDraft);
  }

  @override
  Future<SyncReport> sync() async =>
      const SyncReport(result: SyncResult.noPending);
}
