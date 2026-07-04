import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/format.dart';
import '../../data/goal.dart';
import '../../data/location_category.dart';
import '../../data/mock_store.dart';
import '../../widgets/glass.dart';
import '../../widgets/ring_progress.dart';
import '../../widgets/ui_kit.dart';

/// Per-category working-hours goals with today's progress.
class GoalsScreen extends StatelessWidget {
  const GoalsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = context.watch<MockStore>();
    final goals = store.goals;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Goals'),
        actions: [
          IconButton(
            icon: const Icon(Icons.add_rounded),
            tooltip: 'New goal',
            onPressed: () => _edit(context, store),
          ),
        ],
      ),
      body: AuroraBackground(
        child: goals.isEmpty
            ? EmptyState(
                icon: Icons.flag_rounded,
                title: 'No goals yet',
                message: 'Set a daily target like Office = 8h.',
                action: FilledButton.icon(
                  onPressed: () => _edit(context, store),
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Add goal'),
                ),
              )
            : ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  for (final g in goals)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: _GoalCard(
                        goal: g,
                        progress: store.goalProgress(g),
                        onEdit: () => _edit(context, store, existing: g),
                        onDelete: () => store.removeGoal(g.id),
                      ),
                    ),
                ],
              ),
      ),
    );
  }

  Future<void> _edit(BuildContext context, MockStore store, {Goal? existing}) async {
    final result = await showModalBottomSheet<Goal>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _GoalEditor(existing: existing, store: store),
    );
    if (result == null) return;
    if (existing == null) {
      store.addGoal(result);
    } else {
      store.updateGoal(result);
    }
  }
}

class _GoalCard extends StatelessWidget {
  const _GoalCard({
    required this.goal,
    required this.progress,
    required this.onEdit,
    required this.onDelete,
  });

  final Goal goal;
  final Duration progress;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ratio = goal.target.inMinutes == 0
        ? 0.0
        : progress.inMinutes / goal.target.inMinutes;
    final done = ratio >= 1;
    final color = Color(goal.category.defaultColor);

    return GlassCard(
      onTap: onEdit,
      child: Row(
        children: [
          RingProgress(
            progress: ratio,
            size: 68,
            stroke: 8,
            color: done ? const Color(0xFF00C853) : color,
            center: Text(goal.category.emoji, style: const TextStyle(fontSize: 22)),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(goal.label,
                          style: const TextStyle(
                              fontWeight: FontWeight.w700, fontSize: 15.5)),
                    ),
                    PopupMenuButton<String>(
                      icon: const Icon(Icons.more_vert_rounded),
                      onSelected: (v) => v == 'edit' ? onEdit() : onDelete(),
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: 'edit', child: Text('Edit')),
                        PopupMenuItem(value: 'delete', child: Text('Delete')),
                      ],
                    ),
                  ],
                ),
                Text(
                  '${fmtDur(progress)} of ${fmtDur(goal.target)} · ${goal.daily ? 'daily' : 'weekly'}',
                  style: TextStyle(
                      color: done ? const Color(0xFF00C853) : scheme.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                      fontSize: 12.5),
                ),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: ratio.clamp(0.0, 1.0),
                    minHeight: 6,
                    backgroundColor:
                        scheme.surfaceContainerHighest.withValues(alpha: 0.5),
                    valueColor: AlwaysStoppedAnimation(
                        done ? const Color(0xFF00C853) : color),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _GoalEditor extends StatefulWidget {
  const _GoalEditor({required this.existing, required this.store});
  final Goal? existing;
  final MockStore store;

  @override
  State<_GoalEditor> createState() => _GoalEditorState();
}

class _GoalEditorState extends State<_GoalEditor> {
  late LocationCategory _category;
  late double _hours;
  late bool _daily;
  late TextEditingController _label;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _category = e?.category ?? LocationCategory.office;
    _hours = (e?.target.inMinutes ?? 480) / 60;
    _daily = e?.daily ?? true;
    _label = TextEditingController(text: e?.label ?? _category.label);
  }

  @override
  void dispose() {
    _label.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: EdgeInsets.fromLTRB(
          20, 4, 20, MediaQuery.of(context).viewInsets.bottom + 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.existing == null ? 'New goal' : 'Edit goal',
              style: Theme.of(context)
                  .textTheme
                  .titleLarge
                  ?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 16),
          TextField(
            controller: _label,
            decoration: const InputDecoration(labelText: 'Label'),
          ),
          const SizedBox(height: 16),
          Text('Category', style: Theme.of(context).textTheme.labelLarge),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final c in LocationCategory.values)
                ChoiceChip(
                  selected: _category == c,
                  avatar: Text(c.emoji, style: const TextStyle(fontSize: 15)),
                  label: Text(c.label),
                  onSelected: (_) => setState(() => _category = c),
                ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Text('Target', style: Theme.of(context).textTheme.labelLarge),
              const Spacer(),
              Text('${_hours.toStringAsFixed(_hours % 1 == 0 ? 0 : 1)} h',
                  style: TextStyle(
                      color: scheme.primary, fontWeight: FontWeight.w700)),
            ],
          ),
          Slider(
            value: _hours,
            min: 0.5,
            max: 12,
            divisions: 23,
            label: '${_hours.toStringAsFixed(1)} h',
            onChanged: (v) => setState(() => _hours = v),
          ),
          const SizedBox(height: 8),
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: true, label: Text('Daily')),
              ButtonSegment(value: false, label: Text('Weekly')),
            ],
            selected: {_daily},
            onSelectionChanged: (s) => setState(() => _daily = s.first),
          ),
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: () {
                final g = Goal(
                  id: widget.existing?.id ??
                      'g_${DateTime.now().microsecondsSinceEpoch}',
                  label: _label.text.trim().isEmpty
                      ? _category.label
                      : _label.text.trim(),
                  category: _category,
                  target: Duration(minutes: (_hours * 60).round()),
                  daily: _daily,
                );
                Navigator.of(context).pop(g);
              },
              child: const Text('Save goal'),
            ),
          ),
        ],
      ),
    );
  }
}
