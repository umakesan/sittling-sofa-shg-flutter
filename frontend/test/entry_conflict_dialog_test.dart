import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shg_portal/l10n/app_localizations.dart';
import 'package:shg_portal/models/month_entry.dart';
import 'package:shg_portal/repositories/entry_writer.dart';
import 'package:shg_portal/widgets/entry_conflict_dialog.dart';

void main() {
  testWidgets('shows differing credit and honors the saved-entry choice',
      (tester) async {
    final draft = MonthEntry(
      localId: 'draft',
      groupId: 1,
      entryMonth: '2026-12-01',
      entryMode: EntryMode.manual,
      bankInterestReceived: 0,
      createdAt: DateTime(2026, 12),
      updatedAt: DateTime(2026, 12),
    );
    final saved =
        draft.copyWith(serverId: 7, revision: 2, bankInterestReceived: 420);
    bool? keepDraft;
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Builder(
          builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => reviewEntryConflict(
                    context,
                    EntryConflict(draft, saved),
                    groupName: 'Iyarkai',
                    resolve: (selected, keep) async {
                      expect(selected.saved.revision, 2);
                      keepDraft = keep;
                    },
                  ),
                  child: const Text('Review'),
                ),
              )),
    ));
    await tester.tap(find.text('Review'));
    await tester.pumpAndSettle();
    expect(find.text('Iyarkai · 2026-12'), findsOneWidget);
    expect(find.text('Bank interest received'), findsOneWidget);
    expect(find.text('420.0'), findsOneWidget);
    expect(find.text('Savings collected'), findsNothing);
    await tester.tap(find.text('Keep saved entry'));
    await tester.pumpAndSettle();
    expect(keepDraft, isFalse);
    expect(find.byType(AlertDialog), findsNothing);
  });
}
