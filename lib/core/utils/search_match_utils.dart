import 'package:flutter/material.dart';

import '../../features/locked_notes/services/locked_notes_search_service.dart';
import '../constants/app_colors.dart';

/// Finds all non-overlapping character ranges in [text] that match [query]
/// case-insensitively with Latin diacritic folding.
List<TextRange> findSearchMatchRanges(String text, String query) {
  final normalizedQuery = LockedNotesSearchService.normalize(query);
  if (text.isEmpty || normalizedQuery.isEmpty) {
    return const [];
  }

  final foldedBuffer = StringBuffer();
  final origStartMap = <int>[];
  final origEndMap = <int>[];

  for (int i = 0; i < text.length; i++) {
    final ch = text[i];
    final folded = LockedNotesSearchService.foldLatinDiacritics(
      ch,
    ).toLowerCase();
    for (int j = 0; j < folded.length; j++) {
      foldedBuffer.write(folded[j]);
      origStartMap.add(i);
      origEndMap.add(i + 1);
    }
  }

  final foldedText = foldedBuffer.toString();
  final ranges = <TextRange>[];
  int searchStart = 0;

  while (searchStart <= foldedText.length - normalizedQuery.length) {
    final matchIndex = foldedText.indexOf(normalizedQuery, searchStart);
    if (matchIndex == -1) break;

    final matchEndIndex = matchIndex + normalizedQuery.length - 1;
    ranges.add(
      TextRange(
        start: origStartMap[matchIndex],
        end: origEndMap[matchEndIndex],
      ),
    );
    searchStart = matchIndex + normalizedQuery.length;
  }

  return ranges;
}

/// A [TextEditingController] that highlights all occurrences of [highlightQuery]
/// until [clearHighlight] is called.
class SearchHighlightController extends TextEditingController {
  String? _highlightQuery;

  SearchHighlightController({super.text, String? highlightQuery})
    : _highlightQuery = _normalizeOrNull(highlightQuery);

  static String? _normalizeOrNull(String? query) {
    if (query == null) return null;
    final trimmed = query.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  String? get highlightQuery => _highlightQuery;

  set highlightQuery(String? value) {
    final normalized = _normalizeOrNull(value);
    if (_highlightQuery == normalized) return;
    _highlightQuery = normalized;
    notifyListeners();
  }

  void clearHighlight() {
    if (_highlightQuery == null) return;
    _highlightQuery = null;
    notifyListeners();
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final query = _highlightQuery;
    if (query == null || text.isEmpty) {
      return super.buildTextSpan(
        context: context,
        style: style,
        withComposing: withComposing,
      );
    }

    final ranges = findSearchMatchRanges(text, query);
    if (ranges.isEmpty) {
      return super.buildTextSpan(
        context: context,
        style: style,
        withComposing: withComposing,
      );
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final highlightColor = isDark
        ? AppColors.searchHighlightDark
        : AppColors.searchHighlightLight;
    final highlightStyle = style?.copyWith(
      backgroundColor: highlightColor,
      fontWeight: FontWeight.w600,
    );

    final children = <InlineSpan>[];
    int cursor = 0;

    for (final range in ranges) {
      if (range.start > cursor) {
        children.add(
          TextSpan(text: text.substring(cursor, range.start), style: style),
        );
      }
      children.add(
        TextSpan(
          text: text.substring(range.start, range.end),
          style: highlightStyle,
        ),
      );
      cursor = range.end;
    }

    if (cursor < text.length) {
      children.add(TextSpan(text: text.substring(cursor), style: style));
    }

    return TextSpan(style: style, children: children);
  }
}
