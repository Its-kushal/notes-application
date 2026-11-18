import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/theme/spacing.dart';
import '../../../../l10n/l10n_extension.dart';
import '../controllers/vault_providers.dart';

/// Deduplicated security notice dialog shown when a vault reset request is
/// automatically cancelled upon unlocking or recovering the vault.
class VaultResetCancelledDialog {
  static Future<void> show(
    BuildContext context,
    WidgetRef ref,
    DateTime noticeDate,
  ) async {
    final l10n = contextL10n(context);
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.security, color: AppColors.error),
            AppSpacing.hGapSm,
            Expanded(
              child: Text(
                l10n.securityNotice,
                style: Theme.of(ctx).textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        content: Text(
          l10n.vaultResetCancelledNotice(
            noticeDate.toLocal().toString().split('.')[0],
          ),
          style: Theme.of(ctx).textTheme.bodyMedium,
        ),
        actions: [
          ElevatedButton(
            onPressed: () {
              ref.read(vaultProvider).acknowledgeResetNotice();
              Navigator.of(ctx).pop();
            },
            child: Text(l10n.dismiss),
          ),
        ],
      ),
    );
  }
}
