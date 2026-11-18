import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../../l10n/l10n_extension.dart';

/// Unified back-navigation wrapper providing consistent system [PopScope]
/// and back-button handling across all locked-notes vault screens.
class VaultBackScope extends StatelessWidget {
  final Widget child;
  final FutureOr<bool> Function()? onBackStep;
  final bool enabled;

  const VaultBackScope({
    super.key,
    required this.child,
    this.onBackStep,
    this.enabled = true,
  });

  /// Handles back navigation consistently:
  /// 1. Intercepts multi-step screens if [onBackStep] returns true.
  /// 2. Pops previous route if [Navigator.canPop] is true.
  /// 3. Navigates to `/` (home) if stack is empty (or falls back to maybePop).
  static Future<void> handleBack(
    BuildContext context, {
    FutureOr<bool> Function()? onBackStep,
  }) async {
    if (onBackStep != null) {
      final handled = await onBackStep();
      if (handled) return;
    }

    if (!context.mounted) return;

    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    } else {
      final router = GoRouter.maybeOf(context);
      if (router != null) {
        router.go('/');
      } else {
        await Navigator.of(context).maybePop();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!enabled) return child;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        await handleBack(context, onBackStep: onBackStep);
      },
      child: child,
    );
  }
}

/// Explicit back arrow button for AppBar leading slot in vault screens.
class VaultBackButton extends StatelessWidget {
  final FutureOr<bool> Function()? onBackStep;
  final VoidCallback? onPressed;

  const VaultBackButton({super.key, this.onBackStep, this.onPressed});

  @override
  Widget build(BuildContext context) {
    final l10n = contextL10n(context);
    return IconButton(
      icon: const Icon(Icons.arrow_back),
      tooltip: l10n.back,
      onPressed:
          onPressed ??
          () => VaultBackScope.handleBack(context, onBackStep: onBackStep),
    );
  }
}
