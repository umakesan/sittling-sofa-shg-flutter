import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../database/sync_service.dart';
import '../models/month_entry.dart';
import '../repositories/entry_writer.dart';
import 'groups_provider.dart';
import 'shared_providers.dart';

class EntriesNotifier extends AsyncNotifier<List<MonthEntry>> {
  @override
  Future<List<MonthEntry>> build() =>
      ref.read(entryRepositoryProvider).getAll();

  Future<MonthEntry> createEntry({
    required int groupId,
    required String entryMonth,
    required EntryMode entryMode,
    double savingsCollected = 0,
    double internalLoanPrincipalDisbursed = 0,
    double internalLoanInterestCollected = 0,
    double toBank = 0,
    double fromBank = 0,
    double bankInterestReceived = 0,
    double sofaLoanDisbursed = 0,
    double sofaLoanRepayment = 0,
    double sofaLoanInterestCollected = 0,
    String? notes,
  }) async {
    final now = DateTime.now();
    final entry = MonthEntry(
      localId: const Uuid().v4(),
      groupId: groupId,
      entryMonth: entryMonth,
      entryMode: entryMode,
      savingsCollected: savingsCollected,
      internalLoanPrincipalDisbursed: internalLoanPrincipalDisbursed,
      internalLoanInterestCollected: internalLoanInterestCollected,
      toBank: toBank,
      fromBank: fromBank,
      bankInterestReceived: bankInterestReceived,
      sofaLoanDisbursed: sofaLoanDisbursed,
      sofaLoanRepayment: sofaLoanRepayment,
      sofaLoanInterestCollected: sofaLoanInterestCollected,
      notes: notes,
      warningFlags: [],
      createdAt: now,
      updatedAt: now,
    );
    final saved = await ref.read(entryRepositoryProvider).insert(entry);
    ref.invalidateSelf();
    return saved;
  }

  Future<void> updateEntry(MonthEntry entry) async {
    final updated = entry.copyWith(
      warningFlags: [],
      updatedAt: DateTime.now(),
    );
    await ref.read(entryRepositoryProvider).update(updated);
    ref.invalidateSelf();
  }

  Future<void> resolve(EntryConflict conflict, bool keepDraft) async {
    await ref.read(entryRepositoryProvider).resolve(conflict, keepDraft: keepDraft);
    ref.invalidateSelf();
  }

  Future<SyncReport> sync() async {
    final report = await ref.read(entryRepositoryProvider).sync();
    ref.invalidate(groupsProvider);
    ref.invalidateSelf();
    return report;
  }

}

final entriesProvider =
    AsyncNotifierProvider<EntriesNotifier, List<MonthEntry>>(EntriesNotifier.new);

final pendingCountProvider = Provider<int>((ref) {
  final entries = ref.watch(entriesProvider);
  return entries.maybeWhen(
    data: (list) =>
        list.where((e) => e.syncStatus == SyncStatus.pendingSync).length,
    orElse: () => 0,
  );
});
