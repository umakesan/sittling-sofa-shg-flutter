import 'package:dio/dio.dart';

import '../api/api_client.dart';
import '../models/month_entry.dart';
import '../repositories/entry_writer.dart';
import 'local_db.dart';

enum SyncResult { success, partialFailure, noInternet, noPending }

class SyncIssue {
  const SyncIssue({required this.entry, required this.message, this.conflict});

  final MonthEntry entry;
  final String message;
  final EntryConflict? conflict;
}

class SyncReport {
  final SyncResult result;
  final int synced;
  final int failed;
  final List<SyncIssue> issues;
  final String? errorMessage;

  const SyncReport({
    required this.result,
    this.synced = 0,
    this.failed = 0,
    this.issues = const [],
    this.errorMessage,
  });
}

class SyncService {
  final LocalDb _db;
  final ApiClient _api;

  SyncService({required LocalDb db, required ApiClient api})
      : _db = db,
        _api = api;

  Future<SyncReport> syncPending() async {
    final pending = await _db.getPendingEntries();
    final writer = EntryWriter(_api);
    final issues = <SyncIssue>[];
    var synced = 0;

    for (final entry in pending) {
      try {
        final saved = await writer.save(entry);
        await _db.acceptSyncedEntry(entry, saved);
        synced++;
      } on EntryConflict catch (conflict) {
        issues.add(SyncIssue(
          entry: entry,
          message: 'There is a different saved entry for this month.',
          conflict: conflict,
        ));
      } on DioException catch (error) {
        final body = error.response?.data;
        final detail = body is Map ? body['detail'] : null;
        issues.add(SyncIssue(
          entry: entry,
          message: detail is Map && detail['code'] == 'group_inactive'
              ? 'This group is inactive. Ask an admin to restore it, then sync again.'
              : 'Could not upload this entry. It is still saved on this device.',
        ));
      } catch (_) {
        issues.add(SyncIssue(
          entry: entry,
          message: 'Could not sync this entry. Try again.',
        ));
      }
    }

    String? refreshError;
    try {
      await _db.upsertGroups(await _api.fetchGroups());
      final entries = await _api.fetchEntries();
      await _db
          .upsertServerEntries(entries.map(MonthEntry.fromServerJson).toList());
    } catch (_) {
      refreshError = 'Could not refresh groups or entries. Try Sync again.';
    }

    return SyncReport(
      result: issues.isNotEmpty || refreshError != null
          ? SyncResult.partialFailure
          : pending.isEmpty
              ? SyncResult.noPending
              : SyncResult.success,
      synced: synced,
      failed: issues.length,
      issues: issues,
      errorMessage: refreshError,
    );
  }
}
