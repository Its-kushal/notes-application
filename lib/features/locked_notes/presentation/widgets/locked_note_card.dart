import 'dart:ui';

import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/theme/spacing.dart';
import '../../../../l10n/l10n_extension.dart';
import '../../domain/locked_note_header.dart';

/// Fixed generic 3-bar blurred placeholder representing encrypted content.
///
/// Designed with zero data dependency on note body or content to guarantee
/// architectural privacy and eliminate any possibility of content leakage.
class LockedNoteCardPlaceholder extends StatelessWidget {
  final bool isCompact;

  const LockedNoteCardPlaceholder({super.key, this.isCompact = false});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final barColor = isDark
        ? AppColors.greyLight.withValues(alpha: 0.18)
        : AppColors.greyMedium.withValues(alpha: 0.25);

    return ExcludeSemantics(
      child: ImageFiltered(
        imageFilter: ImageFilter.blur(sigmaX: 2.0, sigmaY: 2.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              height: 7,
              width: double.infinity,
              decoration: BoxDecoration(
                color: barColor,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            const SizedBox(height: 5),
            Container(
              height: 7,
              width: isCompact ? 100 : 160,
              decoration: BoxDecoration(
                color: barColor,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            const SizedBox(height: 5),
            Container(
              height: 7,
              width: isCompact ? 60 : 100,
              decoration: BoxDecoration(
                color: barColor,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A privacy-preserving card for locked notes in list and grid views.
///
/// Holds strictly a [LockedNoteHeader] with title, id, and timestamp.
/// The note body is never passed, never held, and never rendered.
class LockedNoteCard extends StatelessWidget {
  final LockedNoteHeader header;
  final bool isGrid;
  final VoidCallback onTap;
  final VoidCallback? onUnlock;
  final VoidCallback? onDelete;

  const LockedNoteCard({
    super.key,
    required this.header,
    this.isGrid = false,
    required this.onTap,
    this.onUnlock,
    this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final isDark = theme.brightness == Brightness.dark;
    final l10n = contextL10n(context);

    final displayTitle = header.title.trim().isNotEmpty
        ? header.title
        : 'Untitled note';
    final semanticsLabel = '$displayTitle, locked note, content hidden';

    return Semantics(
      label: semanticsLabel,
      button: true,
      child: Card(
        elevation: 1,
        color: isDark ? AppColors.surfaceDark : AppColors.cardLight,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Spacing.sm),
          side: BorderSide(
            color: isDark ? AppColors.charcoal : AppColors.greyLight,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(Spacing.sm),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(Spacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    const ExcludeSemantics(
                      child: Icon(
                        Icons.lock,
                        size: 16,
                        color: AppColors.primary,
                      ),
                    ),
                    const SizedBox(width: Spacing.xs),
                    Expanded(
                      child: ExcludeSemantics(
                        child: Text(
                          displayTitle,
                          style: textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                          maxLines: isGrid ? 2 : 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    if (onUnlock != null || onDelete != null)
                      PopupMenuButton<String>(
                        icon: const Icon(Icons.more_vert, size: 20),
                        tooltip: l10n.noteActions,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                        onSelected: (val) {
                          if (val == 'unlock' && onUnlock != null) {
                            onUnlock!();
                          } else if (val == 'delete' && onDelete != null) {
                            onDelete!();
                          }
                        },
                        itemBuilder: (context) => [
                          if (onUnlock != null)
                            PopupMenuItem(
                              value: 'unlock',
                              child: Row(
                                children: [
                                  const Icon(
                                    Icons.lock_open,
                                    size: 20,
                                    color: AppColors.primary,
                                  ),
                                  const SizedBox(width: Spacing.sm),
                                  Text(l10n.unlockNote),
                                ],
                              ),
                            ),
                          if (onDelete != null)
                            PopupMenuItem(
                              value: 'delete',
                              child: Row(
                                children: [
                                  const Icon(
                                    Icons.delete_forever,
                                    size: 20,
                                    color: AppColors.error,
                                  ),
                                  const SizedBox(width: Spacing.sm),
                                  Text(
                                    l10n.deletePermanently,
                                    style: textTheme.bodyLarge?.copyWith(
                                      color: AppColors.error,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                  ],
                ),
                const SizedBox(height: Spacing.sm),
                LockedNoteCardPlaceholder(isCompact: isGrid),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
