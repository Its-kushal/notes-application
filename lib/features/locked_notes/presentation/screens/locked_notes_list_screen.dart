import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/crypto/security_window_service.dart';
import '../../../../core/theme/spacing.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../../../core/widgets/confirm_dialog.dart';
import '../../../../core/widgets/loading_state.dart';
import '../../../../l10n/l10n_extension.dart';
import '../../../notes/domain/note.dart';
import '../../../notes/domain/note_restore_state.dart';
import '../../../notes/presentation/widgets/notes_empty_view.dart';
import '../../../settings/presentation/controllers/settings_provider.dart';
import '../../domain/locked_note_header.dart';
import '../controllers/vault_providers.dart';
import '../widgets/locked_note_card.dart';
import '../widgets/vault_back_scope.dart';

class LockedNotesListScreen extends ConsumerStatefulWidget {
  const LockedNotesListScreen({super.key});

  @override
  ConsumerState<LockedNotesListScreen> createState() =>
      _LockedNotesListScreenState();
}

class _LockedNotesListScreenState extends ConsumerState<LockedNotesListScreen>
    with WidgetsBindingObserver {
  bool _isSearchOpen = false;
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  Timer? _searchDebounceTimer;
  String _searchQuery = '';
  List<LockedNoteHeader>? _searchResults;
  dynamic _lockedNotifier;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    SecurityWindowService.enableSecure();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(lockedNotesProvider.notifier).loadLockedNotes();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    try {
      _lockedNotifier = ref.read(lockedNotesProvider.notifier);
    } catch (_) {}
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden) {
      _purgeSearch();
      if (mounted) {
        setState(() {});
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _purgeSearch();
    _searchController.dispose();
    _searchFocusNode.dispose();
    _searchDebounceTimer?.cancel();
    SecurityWindowService.disableSecure();
    super.dispose();
  }

  void _toggleSearch() {
    setState(() {
      _isSearchOpen = !_isSearchOpen;
      if (!_isSearchOpen) {
        _purgeSearch();
      } else {
        _searchFocusNode.requestFocus();
      }
    });
  }

  void _purgeSearch() {
    _searchDebounceTimer?.cancel();
    _searchController.clear();
    _searchQuery = '';
    _searchResults = null;
    _isSearchOpen = false;
    try {
      _lockedNotifier?.clearSearch();
    } catch (_) {}
    try {
      final dynamic notifier = ref.read(lockedNotesProvider.notifier);
      notifier.clearSearch();
    } catch (_) {}
  }

  void _onSearchChanged(String query) {
    _searchDebounceTimer?.cancel();
    _searchDebounceTimer = Timer(const Duration(milliseconds: 200), () {
      if (!mounted) return;
      _performSearch(query);
    });
  }

  void _performSearch(String query) {
    final trimmed = query.trim();
    _searchQuery = trimmed;
    if (trimmed.isEmpty) {
      setState(() {
        _searchResults = null;
      });
      return;
    }

    List<LockedNoteHeader> results = [];
    try {
      final dynamic notifier = ref.read(lockedNotesProvider.notifier);
      results = notifier.search(trimmed);
    } catch (_) {}

    setState(() {
      _searchResults = results;
    });

    final announcement = results.isEmpty
        ? (context.mounted
              ? contextL10n(context).noSearchResultsTitle
              : 'No notes found')
        : '${results.length} ${results.length == 1 ? 'note' : 'notes'} found';
    if (context.mounted) {
      try {
        final view = View.of(context);
        SemanticsService.sendAnnouncement(
          view,
          announcement,
          TextDirection.ltr,
        );
      } catch (_) {}
    }
  }

  void _lockAndExit() {
    _purgeSearch();
    ref.read(vaultProvider).lockVault();
    try {
      context.go('/');
    } catch (_) {}
  }

  Future<void> _showDeleteConfirmation(
    BuildContext context,
    LockedNoteHeader header,
  ) async {
    final l10n = contextL10n(context);
    final confirmed = await ConfirmDialog.show(
      context,
      title: l10n.deleteLockedNoteTitle,
      message: l10n.deleteLockedNoteMessage,
      confirmText: l10n.deletePermanently,
      cancelText: l10n.cancel,
      isDestructive: true,
    );

    if (confirmed == true && context.mounted) {
      await ref
          .read(lockedNotesProvider.notifier)
          .deleteLockedNotePermanently(header.id);
      if (context.mounted) {
        AppSnackBar.show(context, message: l10n.lockedNoteDeleted);
        if (_isSearchOpen && _searchQuery.isNotEmpty) {
          _performSearch(_searchController.text);
        }
      }
    }
  }

  List<LockedNoteHeader> _getHeaders(LockedNotesNotifier notifier) {
    try {
      final h = notifier.headers;
      if (h.isNotEmpty) return h;
    } catch (_) {}

    try {
      return notifier.notes
          .map(
            (n) => LockedNoteHeader(
              id: n.id,
              title: n.title,
              updatedAt: DateTime.fromMillisecondsSinceEpoch(n.updatedAt),
            ),
          )
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> _handleCardTap(LockedNoteHeader header) async {
    final activeQuery = (_isSearchOpen && _searchQuery.trim().isNotEmpty)
        ? _searchQuery.trim()
        : null;

    Note? note;
    try {
      final dynamic notifier = ref.read(lockedNotesProvider.notifier);
      note = await notifier.getDecryptedNote(header.id);
    } catch (_) {}

    // Fallback if getDecryptedNote is not present (e.g. older mocks)
    if (note == null) {
      try {
        final existing = ref
            .read(lockedNotesProvider)
            .notes
            .where((n) => n.id == header.id);
        if (existing.isNotEmpty) {
          note = existing.first;
        }
      } catch (_) {}
    }

    if (mounted && note != null) {
      await context.push(
        '/note/${note.id}',
        extra: activeQuery != null
            ? NoteEditorLaunchArgs(note: note, searchQuery: activeQuery)
            : note,
      );
      if (mounted) {
        await ref.read(lockedNotesProvider.notifier).loadLockedNotes();
        if (_isSearchOpen && _searchQuery.isNotEmpty) {
          _performSearch(_searchController.text);
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final vaultNotifier = ref.watch(vaultProvider);
    final l10n = contextL10n(context);
    if (!vaultNotifier.isUnlocked) {
      if (_isSearchOpen) {
        _purgeSearch();
      }
      final isCurrentRoute = ModalRoute.of(context)?.isCurrent ?? true;
      if (isCurrentRoute) {
        // Vault was locked while on the locked notes list -> return to unlock.
        // When a locked note editor is pushed above this route, leave it on top
        // so its inline VaultUnlockScreen overlay preserves scroll/cursor state.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && (ModalRoute.of(context)?.isCurrent ?? true)) {
            try {
              context.go('/unlock');
            } catch (_) {}
          }
        });
      }
      return Scaffold(
        body: Center(child: LoadingState(message: l10n.vaultLocked)),
      );
    }

    final lockedState = ref.watch(lockedNotesProvider);
    final settingsNotifier = ref.watch(settingsProvider);
    final isGrid = settingsNotifier.lockedNotesLayout == 'grid';
    final allHeaders = _getHeaders(lockedState);

    final bool isSearching = _isSearchOpen && _searchQuery.isNotEmpty;
    List<LockedNoteHeader> displayedHeaders;
    if (isSearching) {
      try {
        final dynamic notifier = ref.read(lockedNotesProvider.notifier);
        displayedHeaders = notifier.search(_searchQuery);
      } catch (_) {
        displayedHeaders = _searchResults ?? const [];
      }
    } else {
      displayedHeaders = allHeaders;
    }

    return VaultBackScope(
      child: Scaffold(
        appBar: AppBar(
          title: Text(l10n.lockedNotes),
          leading: const VaultBackButton(),
          actions: [
            IconButton(
              icon: const Icon(Icons.search),
              tooltip: l10n.searchNotes,
              onPressed: _toggleSearch,
            ),
            IconButton(
              icon: Icon(
                isGrid ? Icons.view_agenda_outlined : Icons.grid_view_outlined,
              ),
              tooltip: isGrid ? l10n.switchToList : l10n.switchToGrid,
              onPressed: () =>
                  ref.read(settingsProvider.notifier).toggleLockedNotesLayout(),
            ),
            IconButton(
              icon: const Icon(Icons.lock_outline),
              tooltip: l10n.lockVaultNow,
              onPressed: _lockAndExit,
            ),
          ],
        ),
        body: Column(
          children: [
            if (_isSearchOpen)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: Spacing.md,
                  vertical: Spacing.sm,
                ),
                child: TextField(
                  key: const Key('locked_notes_search_field'),
                  controller: _searchController,
                  focusNode: _searchFocusNode,
                  autofocus: true,
                  keyboardType: TextInputType.text,
                  enableSuggestions: false,
                  autocorrect: false,
                  enableIMEPersonalizedLearning: false,
                  style: Theme.of(context).textTheme.bodyLarge,
                  decoration: InputDecoration(
                    hintText: l10n.searchNotes,
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: _searchController.text.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear),
                            tooltip: l10n.clearSearch,
                            onPressed: () {
                              _searchDebounceTimer?.cancel();
                              _searchController.clear();
                              _performSearch('');
                            },
                          )
                        : null,
                    filled: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none,
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: Spacing.md,
                      vertical: Spacing.sm,
                    ),
                  ),
                  onChanged: _onSearchChanged,
                ),
              ),
            Expanded(
              child: Builder(
                builder: (context) {
                  if (lockedState.isLoading) {
                    return LoadingState(message: l10n.decryptingNotes);
                  }

                  if (displayedHeaders.isEmpty) {
                    if (isSearching) {
                      return const NotesEmptyView(isSearch: true);
                    }
                    return NotesEmptyView(
                      customTitle: l10n.lockedNotesEmptyTitle,
                      customSubtitle: l10n.lockedNotesEmptyMessage,
                      icon: Icons.lock_outline,
                    );
                  }

                  if (isGrid) {
                    return GridView.builder(
                      padding: const EdgeInsets.all(Spacing.md),
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 2,
                            mainAxisSpacing: Spacing.sm,
                            crossAxisSpacing: Spacing.sm,
                            childAspectRatio: 0.9,
                          ),
                      itemCount: displayedHeaders.length,
                      itemBuilder: (context, index) {
                        final header = displayedHeaders[index];
                        return LockedNoteCard(
                          header: header,
                          isGrid: true,
                          onTap: () => _handleCardTap(header),
                          onUnlock: () async {
                            await ref
                                .read(lockedNotesProvider.notifier)
                                .unlockNote(header.id);
                            if (context.mounted) {
                              AppSnackBar.show(
                                context,
                                message: l10n.noteUnlocked,
                              );
                            }
                          },
                          onDelete: () =>
                              _showDeleteConfirmation(context, header),
                        );
                      },
                    );
                  }

                  return ListView.separated(
                    padding: const EdgeInsets.all(Spacing.md),
                    itemCount: displayedHeaders.length,
                    separatorBuilder: (_, _) =>
                        const SizedBox(height: Spacing.sm),
                    itemBuilder: (context, index) {
                      final header = displayedHeaders[index];
                      return LockedNoteCard(
                        header: header,
                        isGrid: false,
                        onTap: () => _handleCardTap(header),
                        onUnlock: () async {
                          await ref
                              .read(lockedNotesProvider.notifier)
                              .unlockNote(header.id);
                          if (context.mounted) {
                            AppSnackBar.show(
                              context,
                              message: l10n.noteUnlocked,
                            );
                          }
                        },
                        onDelete: () =>
                            _showDeleteConfirmation(context, header),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
