import 'package:dio/dio.dart';

import '../api/api_client.dart';
import '../models/month_entry.dart';

class EntryConflict implements Exception {
  const EntryConflict(this.draft, this.saved);

  final MonthEntry draft;
  final MonthEntry saved;

  static Map<String, Object?> values(MonthEntry entry) {
    final values = <String, Object?>{
      'Savings collected': entry.savingsCollected,
      'Internal loan principal': entry.internalLoanPrincipalDisbursed,
      'Internal loan interest': entry.internalLoanInterestCollected,
      'To Bank': entry.toBank,
      'From Bank': entry.fromBank,
      'Bank interest received': entry.bankInterestReceived,
      'SOFA disbursed': entry.sofaLoanDisbursed,
      'SOFA repaid': entry.sofaLoanRepayment,
      'SOFA interest': entry.sofaLoanInterestCollected,
      'Notes': entry.notes?.trim() ?? '',
    };
    return values.map((key, value) => MapEntry(
          key,
          value is double ? (value * 100).round() / 100 : value,
        ));
  }

  bool get identical {
    final local = values(draft);
    final remote = values(saved);
    return local.entries.every((item) => remote[item.key] == item.value);
  }
}

class EntryWriter {
  const EntryWriter(this.api);

  final ApiClient api;

  Future<MonthEntry> save(MonthEntry draft) async {
    try {
      final payload = draft.toApiPayload();
      final id = draft.serverId;
      final json = id == null
          ? await api.createEntry(payload)
          : await api.updateEntry(id, {
              ...payload,
              'expected_revision': draft.revision ?? 0,
            });
      return MonthEntry.fromServerJson(json);
    } on DioException catch (error) {
      final body = error.response?.data;
      final detail = body is Map ? body['detail'] : null;
      final saved = detail is Map && detail['code'] == 'entry_conflict'
          ? detail['entry']
          : null;
      if (saved is! Map<String, dynamic>) rethrow;

      final conflict = EntryConflict(draft, MonthEntry.fromServerJson(saved));
      if (conflict.identical) return conflict.saved;
      throw conflict;
    }
  }

  Future<MonthEntry> resolve(EntryConflict conflict,
      {required bool keepDraft}) async {
    if (keepDraft) {
      return save(conflict.draft.copyWith(
        serverId: conflict.saved.serverId,
        revision: conflict.saved.revision,
      ));
    }
    final current = MonthEntry.fromServerJson(
      await api.fetchEntry(conflict.saved.serverId!),
    );
    if (current.revision != conflict.saved.revision) {
      final updatedConflict = EntryConflict(conflict.draft, current);
      if (!updatedConflict.identical) throw updatedConflict;
    }
    return current;
  }
}
