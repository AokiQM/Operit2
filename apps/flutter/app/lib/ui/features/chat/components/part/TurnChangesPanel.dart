// ignore_for_file: file_names

import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';

import 'package:operit2/l10n/AppLocalization.dart';

import 'FileDiffDisplay.dart';

/// One file mutated during the current reply turn.
class TurnFileChange {
  const TurnFileChange({
    required this.path,
    required this.diffContent,
    required this.action,
    required this.details,
  });

  final String path;
  final String diffContent;
  final String action;
  final String details;
}

/// Aggregates every mutated file of a single reply into one collapsible card.
///
/// The card is what makes "what the model actually changed" visible at the
/// reasoning layer, instead of requiring the reader to open each tool row.
class TurnChangesPanel extends StatefulWidget {
  const TurnChangesPanel({
    super.key,
    required this.changes,
    required this.textColor,
    this.initiallyExpanded = true,
  });

  final List<TurnFileChange> changes;
  final Color textColor;
  final bool initiallyExpanded;

  @override
  State<TurnChangesPanel> createState() => _TurnChangesPanelState();
}

class _TurnChangesPanelState extends State<TurnChangesPanel> {
  late bool _expanded = widget.initiallyExpanded;
  bool? _userOverride;

  @override
  void didUpdateWidget(covariant TurnChangesPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_userOverride == null &&
        oldWidget.initiallyExpanded != widget.initiallyExpanded) {
      _expanded = widget.initiallyExpanded;
    }
  }

  int get _added =>
      widget.changes.fold(0, (sum, c) => sum + _countLines(c.diffContent, '+'));

  int get _removed =>
      widget.changes.fold(0, (sum, c) => sum + _countLines(c.diffContent, '-'));

  @override
  Widget build(BuildContext context) {
    if (widget.changes.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final color = theme.colorScheme.onSurfaceVariant;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        InkWell(
          onTap: () => setState(() {
            _expanded = !_expanded;
            _userOverride = _expanded;
          }),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
            child: Row(
              children: [
                Icon(
                  Icons.difference_outlined,
                  size: 16,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 6),
                Text(
                  l10n.turnChangesTitle(widget.changes.length),
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: color,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '+$_added',
                  style: TextStyle(
                    fontSize: 12,
                    fontFeatures: const [FontFeature.tabularFigures()],
                    color: theme.colorScheme.primary,
                  ),
                ),
                const SizedBox(width: 4),
                Text(
                  '-$_removed',
                  style: TextStyle(
                    fontSize: 12,
                    fontFeatures: const [FontFeature.tabularFigures()],
                    color: theme.colorScheme.error,
                  ),
                ),
                const Spacer(),
                AnimatedRotation(
                  turns: _expanded ? 0.25 : 0,
                  duration: const Duration(milliseconds: 160),
                  child: Icon(Icons.chevron_right, size: 16, color: color),
                ),
              ],
            ),
          ),
        ),
        AnimatedCrossFade(
          duration: const Duration(milliseconds: 160),
          crossFadeState:
              _expanded ? CrossFadeState.showSecond : CrossFadeState.showFirst,
          firstChild: const SizedBox(width: double.infinity, height: 0),
          secondChild: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final change in widget.changes)
                FileDiffDisplay(
                  key: ValueKey('turn-change-${change.path}'),
                  diff: FileDiff(
                    path: change.path,
                    diffContent: change.diffContent,
                    details: change.details,
                  ),
                  actionTitle: change.action,
                ),
            ],
          ),
        ),
      ],
    );
  }
}

int _countLines(String diff, String prefix) {
  var count = 0;
  for (final line in diff.split('\n')) {
    if (line.startsWith(prefix) &&
        !line.startsWith('${prefix}${prefix}${prefix}')) {
      count += 1;
    }
  }
  return count;
}
