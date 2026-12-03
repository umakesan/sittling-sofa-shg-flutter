import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../models/group.dart';
import '../l10n/app_localizations.dart';
import '../providers/groups_provider.dart';
import '../providers/shared_providers.dart';
import 'create_group_screen.dart';

class ManageGroupsScreen extends ConsumerStatefulWidget {
  const ManageGroupsScreen({super.key});

  @override
  ConsumerState<ManageGroupsScreen> createState() => _ManageGroupsScreenState();
}

class _ManageGroupsScreenState extends ConsumerState<ManageGroupsScreen> {
  bool _active = true;
  bool _saving = false;

  Future<void> _setActive(Group group) async {
    setState(() => _saving = true);
    try {
      final api = ref.read(apiClientProvider);
      if (group.isActive) {
        final loans = await api.fetchSofaLoans(group.id);
        if (!mounted) return;
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text('Deactivate ${group.name}?'),
            content: Text(loans.any((loan) => loan.isActive)
                ? 'History and the outstanding SOFA loan will remain. Restore the group before recording a new repayment.'
                : 'The group will be hidden from collection lists. Its entries and loan history will remain.'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Deactivate'),
              ),
            ],
          ),
        );
        if (confirmed != true || !mounted) return;
      }
      await api.updateGroup(group.id, {'is_active': !group.isActive});
      if (!mounted) return;
      ref.invalidate(managedGroupsProvider);
      await ref.read(groupsProvider.notifier).refreshFromServer();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text('Could not update the group. Try again.')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final groups = ref.watch(managedGroupsProvider);
    return Scaffold(
      appBar: AppBar(
        title: Text(AppLocalizations.of(context).manageGroups),
        actions: [
          TextButton.icon(
            onPressed:
                _saving ? null : () => context.push('/admin/create-group'),
            icon: const Icon(Icons.add),
            label: const Text('Add group'),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Column(
            children: [
              const SizedBox(height: 16),
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: true, label: Text('Active')),
                  ButtonSegment(value: false, label: Text('Inactive')),
                ],
                selected: {_active},
                onSelectionChanged: (value) =>
                    setState(() => _active = value.single),
              ),
              Expanded(
                child: groups.when(
                  loading: () =>
                      const Center(child: CircularProgressIndicator()),
                  error: (_, __) => Center(
                    child: TextButton(
                      onPressed: () => ref.invalidate(managedGroupsProvider),
                      child: const Text('Could not load groups. Retry'),
                    ),
                  ),
                  data: (groups) {
                    final visible =
                        groups.where((g) => g.isActive == _active).toList();
                    if (visible.isEmpty) {
                      return const Center(
                          child: Text('No groups in this list.'));
                    }
                    return ListView.builder(
                      padding: const EdgeInsets.all(12),
                      itemCount: visible.length,
                      itemBuilder: (context, index) {
                        final group = visible[index];
                        return Card(
                          child: ListTile(
                            title: Text(group.name),
                            subtitle:
                                Text('${group.villageName} · ${group.code}'),
                            trailing: PopupMenuButton<String>(
                              tooltip: 'Actions for ${group.name}',
                              enabled: !_saving,
                              onSelected: (action) {
                                if (action == 'ledger') {
                                  context.push('/ledger/${group.id}');
                                } else if (action == 'edit') {
                                  context
                                      .push('/admin/groups/${group.id}/edit');
                                } else {
                                  _setActive(group);
                                }
                              },
                              itemBuilder: (_) => [
                                const PopupMenuItem(
                                    value: 'ledger',
                                    child: Text('View ledger')),
                                if (group.isActive)
                                  const PopupMenuItem(
                                      value: 'edit', child: Text('Edit group')),
                                PopupMenuItem(
                                  value: 'status',
                                  child: Text(group.isActive
                                      ? 'Deactivate'
                                      : 'Restore'),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class EditGroupScreen extends ConsumerWidget {
  const EditGroupScreen({super.key, required this.groupId});

  final int groupId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ref.watch(managedGroupsProvider).when(
          loading: () =>
              const Scaffold(body: Center(child: CircularProgressIndicator())),
          error: (_, __) => Scaffold(
            appBar: AppBar(title: const Text('Edit Group')),
            body: Center(
              child: TextButton(
                onPressed: () => ref.invalidate(managedGroupsProvider),
                child: const Text('Could not load group. Retry'),
              ),
            ),
          ),
          data: (groups) {
            final group =
                groups.where((group) => group.id == groupId).firstOrNull;
            return group == null
                ? Scaffold(
                    appBar: AppBar(),
                    body: const Center(child: Text('Group not found.')))
                : CreateGroupScreen(group: group);
          },
        );
  }
}
