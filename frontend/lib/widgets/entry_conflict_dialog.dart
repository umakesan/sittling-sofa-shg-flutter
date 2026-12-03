import 'package:flutter/material.dart';

import '../database/sync_service.dart';
import '../models/group.dart';
import '../repositories/entry_writer.dart';

Future<bool> reviewEntryConflict(
  BuildContext context,
  EntryConflict conflict, {
  required String groupName,
  required Future<void> Function(EntryConflict, bool) resolve,
}) async {
  while (true) {
    if (!context.mounted) return false;
    final local = EntryConflict.values(conflict.draft);
    final saved = EntryConflict.values(conflict.saved);
    final different = local.keys.where((key) => local[key] != saved[key]);
    final choice = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Choose which entry to keep'),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('$groupName · ${conflict.draft.entryMonth.substring(0, 7)}'),
              const SizedBox(height: 12),
              const Row(children: [
                Expanded(child: Text('Field')),
                Expanded(child: Text('My entry')),
                Expanded(child: Text('Saved entry')),
              ]),
              for (final field in different)
                Container(
                  margin: const EdgeInsets.only(top: 6),
                  padding: const EdgeInsets.all(6),
                  color: Theme.of(context).colorScheme.secondaryContainer,
                  child: Row(children: [
                    Expanded(child: Text(field)),
                    Expanded(child: Text('${local[field]}')),
                    Expanded(child: Text('${saved[field]}')),
                  ]),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          OutlinedButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep saved entry'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Keep my entry'),
          ),
        ],
      ),
    );
    if (choice == null || !context.mounted) return false;
    try {
      await resolve(conflict, choice);
      return true;
    } on EntryConflict catch (newer) {
      conflict = newer;
    }
  }
}

Future<void> showSyncIssues(
  BuildContext context,
  SyncReport report,
  List<Group> groups,
  Future<void> Function(EntryConflict, bool) resolve,
) async {
  if (report.issues.isEmpty && report.errorMessage == null) return;
  String name(int groupId) =>
      groups.where((group) => group.id == groupId).firstOrNull?.name ??
      'Group $groupId';
  final issue = await showDialog<SyncIssue>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Sync issues'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (report.errorMessage case final message?) Text(message),
            for (final issue in report.issues)
              ListTile(
                title: Text(
                    '${name(issue.entry.groupId)} · ${issue.entry.entryMonth.substring(0, 7)}'),
                subtitle: Text(issue.message),
                trailing: issue.conflict == null
                    ? null
                    : const Icon(Icons.chevron_right),
                onTap: issue.conflict == null
                    ? null
                    : () => Navigator.pop(context, issue),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close')),
      ],
    ),
  );
  final conflict = issue?.conflict;
  if (!context.mounted || conflict == null) return;
  try {
    await reviewEntryConflict(
      context,
      conflict,
      groupName: name(conflict.draft.groupId),
      resolve: resolve,
    );
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('Entry still pending. Sync again to retry.')),
      );
    }
  }
}
