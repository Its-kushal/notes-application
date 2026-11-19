import '../../notes/domain/checklist_item.dart';
import '../../notes/domain/note.dart';
import '../domain/locked_note_header.dart';

/// Lightweight decrypted note representation used solely for ephemeral in-memory indexing.
///
/// Plaintext note body is held only in memory during an active unlocked vault session.
/// Never persisted to disk, database, FTS tables, or log files.
class DecryptedNoteEntry {
  final String id;
  final String title;
  final String body;
  final DateTime updatedAt;

  const DecryptedNoteEntry({
    required this.id,
    required this.title,
    required this.body,
    required this.updatedAt,
  });

  factory DecryptedNoteEntry.fromNote(Note note) {
    String content = note.body;
    if (note.isChecklistMode && note.checklistJson != null) {
      try {
        final items = ChecklistItem.parseList(note.checklistJson!);
        final checklistText = items.map((e) => e.text).join(' ');
        content = '$content $checklistText'.trim();
      } catch (_) {}
    }
    return DecryptedNoteEntry(
      id: note.id,
      title: note.title,
      body: content,
      updatedAt: DateTime.fromMillisecondsSinceEpoch(note.updatedAt),
    );
  }
}

class _SearchIndexItem {
  final LockedNoteHeader header;
  final String normalizedTitle;
  final String normalizedBody;

  const _SearchIndexItem({
    required this.header,
    required this.normalizedTitle,
    required this.normalizedBody,
  });
}

/// Ephemeral in-memory search service for locked notes.
///
/// Features:
/// - Case-insensitive matching across decrypted note titles and bodies.
/// - Hand-written Latin diacritic folding without external dependencies.
/// - Ephemeral lifecycle: index and results are completely cleared on vault lock,
///   backgrounding, timeout, or screen exit.
/// - Returns privacy-preserving [LockedNoteHeader] objects only, ensuring zero body leakage.
class LockedNotesSearchService {
  final List<_SearchIndexItem> _index = [];

  bool get isIndexed => _index.isNotEmpty;
  int get indexedCount => _index.length;

  static final Map<String, String> _diacriticMap = {
    // a
    'à': 'a',
    'á': 'a',
    'â': 'a',
    'ã': 'a',
    'ä': 'a',
    'å': 'a',
    'ā': 'a',
    'ă': 'a',
    'ą': 'a',
    'ǎ': 'a',
    'ǟ': 'a',
    'ǡ': 'a',
    'ǻ': 'a',
    'ȁ': 'a',
    'ȃ': 'a',
    'ȧ': 'a',
    'ạ': 'a',
    'ả': 'a',
    'ấ': 'a',
    'ầ': 'a',
    'ẩ': 'a',
    'ẫ': 'a',
    'ậ': 'a',
    'ắ': 'a',
    'ằ': 'a',
    'ẳ': 'a',
    'ẵ': 'a',
    'ặ': 'a',
    'À': 'A',
    'Á': 'A',
    'Â': 'A',
    'Ã': 'A',
    'Ä': 'A',
    'Å': 'A',
    'Ā': 'A',
    'Ă': 'A',
    'Ą': 'A',
    'Ǎ': 'A',
    'Ǟ': 'A',
    'Ǡ': 'A',
    'Ǻ': 'A',
    'Ȁ': 'A',
    'Ȃ': 'A',
    'Ȧ': 'A',
    'Ạ': 'A',
    'Ả': 'A',
    'Ấ': 'A',
    'Ầ': 'A',
    'Ẩ': 'A',
    'Ẫ': 'A',
    'Ậ': 'A',
    'Ắ': 'A',
    'Ằ': 'A',
    'Ẳ': 'A',
    'Ẵ': 'A',
    'Ặ': 'A',
    'æ': 'ae', 'ǽ': 'ae', 'Æ': 'AE', 'Ǽ': 'AE',
    // c
    'ç': 'c', 'ć': 'c', 'ĉ': 'c', 'ċ': 'c', 'č': 'c', 'ƈ': 'c',
    'Ç': 'C', 'Ć': 'C', 'Ĉ': 'C', 'Ċ': 'C', 'Č': 'C', 'Ƈ': 'C',
    // d
    'ď': 'd', 'đ': 'd', 'ð': 'd', 'ƌ': 'd', 'ȡ': 'd',
    'Ď': 'D', 'Đ': 'D', 'Ð': 'D', 'Ƌ': 'D',
    // e
    'è': 'e',
    'é': 'e',
    'ê': 'e',
    'ë': 'e',
    'ē': 'e',
    'ĕ': 'e',
    'ė': 'e',
    'ę': 'e',
    'ě': 'e',
    'ȅ': 'e',
    'ȇ': 'e',
    'ẹ': 'e',
    'ẻ': 'e',
    'ẽ': 'e',
    'ế': 'e',
    'ề': 'e',
    'ể': 'e',
    'ễ': 'e',
    'ệ': 'e',
    'È': 'E',
    'É': 'E',
    'Ê': 'E',
    'Ë': 'E',
    'Ē': 'E',
    'Ĕ': 'E',
    'Ė': 'E',
    'Ę': 'E',
    'Ě': 'E',
    'Ȅ': 'E',
    'Ȇ': 'E',
    'Ẹ': 'E',
    'Ẻ': 'E',
    'Ẽ': 'E',
    'Ế': 'E',
    'Ề': 'E',
    'Ể': 'E',
    'Ễ': 'E',
    'Ệ': 'E',
    // g
    'ĝ': 'g', 'ğ': 'g', 'ġ': 'g', 'ģ': 'g', 'ǥ': 'g', 'ǧ': 'g', 'ǵ': 'g',
    'Ĝ': 'G', 'Ğ': 'G', 'Ġ': 'G', 'Ģ': 'G', 'Ǥ': 'G', 'Ǧ': 'G', 'Ǵ': 'G',
    // h
    'ĥ': 'h', 'ħ': 'h', 'ȟ': 'h',
    'Ĥ': 'H', 'Ħ': 'H', 'Ȟ': 'H',
    // i
    'ì': 'i',
    'í': 'i',
    'î': 'i',
    'ï': 'i',
    'ĩ': 'i',
    'ī': 'i',
    'ĭ': 'i',
    'į': 'i',
    'ı': 'i',
    'ǐ': 'i',
    'ȉ': 'i',
    'ȋ': 'i',
    'ỉ': 'i',
    'ị': 'i',
    'Ì': 'I',
    'Í': 'I',
    'Î': 'I',
    'Ï': 'I',
    'Ĩ': 'I',
    'Ī': 'I',
    'Ĭ': 'I',
    'Į': 'I',
    'İ': 'I',
    'Ǐ': 'I',
    'Ȉ': 'I',
    'Ȋ': 'I',
    'Ỉ': 'I',
    'Ị': 'I',
    // j
    'ĵ': 'j', 'ǰ': 'j',
    'Ĵ': 'J',
    // k
    'ķ': 'k', 'ƙ': 'k', 'ǩ': 'k',
    'Ķ': 'K', 'Ƙ': 'K', 'Ǩ': 'K',
    // l
    'ĺ': 'l', 'ļ': 'l', 'ľ': 'l', 'ŀ': 'l', 'ł': 'l', 'ƚ': 'l', 'ȴ': 'l',
    'Ĺ': 'L', 'Ļ': 'L', 'Ľ': 'L', 'Ŀ': 'L', 'Ł': 'L', 'Ƚ': 'L',
    // n
    'ñ': 'n',
    'ń': 'n',
    'ņ': 'n',
    'ň': 'n',
    'ŉ': 'n',
    'ŋ': 'n',
    'ǹ': 'n',
    'ȵ': 'n',
    'Ñ': 'N', 'Ń': 'N', 'Ņ': 'N', 'Ň': 'N', 'Ŋ': 'N', 'Ǹ': 'N',
    // o
    'ò': 'o',
    'ó': 'o',
    'ô': 'o',
    'õ': 'o',
    'ö': 'o',
    'ø': 'o',
    'ō': 'o',
    'ŏ': 'o',
    'ő': 'o',
    'ơ': 'o',
    'ǒ': 'o',
    'ǫ': 'o',
    'ǭ': 'o',
    'ǿ': 'o',
    'ȍ': 'o',
    'ȏ': 'o',
    'ȫ': 'o',
    'ȭ': 'o',
    'ȯ': 'o',
    'ȱ': 'o',
    'ọ': 'o',
    'ỏ': 'o',
    'ố': 'o',
    'ồ': 'o',
    'ổ': 'o',
    'ỗ': 'o',
    'ộ': 'o',
    'ớ': 'o',
    'ờ': 'o',
    'ở': 'o',
    'ỡ': 'o',
    'ợ': 'o',
    'Ò': 'O',
    'Ó': 'O',
    'Ô': 'O',
    'Õ': 'O',
    'Ö': 'O',
    'Ø': 'O',
    'Ō': 'O',
    'Ŏ': 'O',
    'Ő': 'O',
    'Ơ': 'O',
    'Ǒ': 'O',
    'Ǫ': 'O',
    'Ǭ': 'O',
    'Ǿ': 'O',
    'Ȍ': 'O',
    'Ȏ': 'O',
    'Ȫ': 'O',
    'Ȭ': 'O',
    'Ȯ': 'O',
    'Ȱ': 'O',
    'Ọ': 'O',
    'Ỏ': 'O',
    'Ố': 'O',
    'Ồ': 'O',
    'Ổ': 'O',
    'Ỗ': 'O',
    'Ộ': 'O',
    'Ớ': 'O',
    'Ờ': 'O',
    'Ở': 'O',
    'Ỡ': 'O',
    'Ợ': 'O',
    'œ': 'oe', 'Œ': 'OE',
    // p
    'ƥ': 'p', 'Ƥ': 'P',
    // r
    'ŕ': 'r', 'ŗ': 'r', 'ř': 'r', 'ȑ': 'r', 'ȓ': 'r',
    'Ŕ': 'R', 'Ŗ': 'R', 'Ř': 'R', 'Ȑ': 'R', 'Ȓ': 'R',
    // s
    'ś': 's', 'ŝ': 's', 'ş': 's', 'š': 's', 'ș': 's', 'ȿ': 's',
    'Ś': 'S', 'Ŝ': 'S', 'Ş': 'S', 'Š': 'S', 'Ș': 'S',
    'ß': 'ss',
    // t
    'ţ': 't', 'ť': 't', 'ŧ': 't', 'ț': 't', 'ƭ': 't', 'ȶ': 't',
    'Ţ': 'T', 'Ť': 'T', 'Ŧ': 'T', 'Ț': 'T', 'Ƭ': 'T',
    // u
    'ù': 'u',
    'ú': 'u',
    'û': 'u',
    'ü': 'u',
    'ũ': 'u',
    'ū': 'u',
    'ŭ': 'u',
    'ů': 'u',
    'ű': 'u',
    'ų': 'u',
    'ư': 'u',
    'ǔ': 'u',
    'ǖ': 'u',
    'ǘ': 'u',
    'ǚ': 'u',
    'ǜ': 'u',
    'ȕ': 'u',
    'ȗ': 'u',
    'ụ': 'u',
    'ủ': 'u',
    'ứ': 'u',
    'ừ': 'u',
    'ử': 'u',
    'ữ': 'u',
    'ự': 'u',
    'Ù': 'U',
    'Ú': 'U',
    'Û': 'U',
    'Ü': 'U',
    'Ũ': 'U',
    'Ū': 'U',
    'Ŭ': 'U',
    'Ů': 'U',
    'Ű': 'U',
    'Ų': 'U',
    'Ư': 'U',
    'Ǔ': 'U',
    'Ǖ': 'U',
    'Ǘ': 'U',
    'Ǚ': 'U',
    'Ǜ': 'U',
    'Ȕ': 'U',
    'Ȗ': 'U',
    'Ụ': 'U',
    'Ủ': 'U',
    'Ứ': 'U',
    'Ừ': 'U',
    'Ử': 'U',
    'Ữ': 'U',
    'Ự': 'U',
    // w
    'ŵ': 'w', 'ẁ': 'w', 'ẃ': 'w', 'ẅ': 'w',
    'Ŵ': 'W', 'Ẁ': 'W', 'Ẃ': 'W', 'Ẅ': 'W',
    // y
    'ý': 'y',
    'ÿ': 'y',
    'ŷ': 'y',
    'ȳ': 'y',
    'ẏ': 'y',
    'ỳ': 'y',
    'ỷ': 'y',
    'ỹ': 'y',
    'ỵ': 'y',
    'Ý': 'Y',
    'Ÿ': 'Y',
    'Ŷ': 'Y',
    'Ȳ': 'Y',
    'Ẏ': 'Y',
    'Ỳ': 'Y',
    'Ỷ': 'Y',
    'Ỹ': 'Y',
    'Ỵ': 'Y',
    // z
    'ź': 'z', 'ż': 'z', 'ž': 'z', 'ƶ': 'z', 'ȥ': 'z',
    'Ź': 'Z', 'Ż': 'Z', 'Ž': 'Z', 'Ƶ': 'Z', 'Ȥ': 'Z',
  };

  /// Hand-written Latin diacritic folding.
  static String foldLatinDiacritics(String input) {
    if (input.isEmpty) return input;
    final buffer = StringBuffer();
    for (int i = 0; i < input.length; i++) {
      final char = input[i];
      final folded = _diacriticMap[char];
      if (folded != null) {
        buffer.write(folded);
      } else {
        buffer.write(char);
      }
    }
    return buffer.toString();
  }

  /// Normalizes input string for search matching: folds diacritics and converts to lower case.
  static String normalize(String input) {
    return foldLatinDiacritics(input).toLowerCase().trim();
  }

  /// Initializes the in-memory search index from a list of decrypted note entries.
  void initialize(List<DecryptedNoteEntry> entries) {
    _index.clear();
    for (final entry in entries) {
      _index.add(
        _SearchIndexItem(
          header: LockedNoteHeader(
            id: entry.id,
            title: entry.title,
            updatedAt: entry.updatedAt,
          ),
          normalizedTitle: normalize(entry.title),
          normalizedBody: normalize(entry.body),
        ),
      );
    }
  }

  /// Convenience initialization directly from decrypted [Note] models.
  void initializeFromNotes(List<Note> notes) {
    initialize(notes.map((n) => DecryptedNoteEntry.fromNote(n)).toList());
  }

  /// Searches titles and bodies case-insensitively with diacritic folding.
  ///
  /// Returns matching [LockedNoteHeader] list.
  List<LockedNoteHeader> search(String query) {
    final normalizedQuery = normalize(query);
    if (normalizedQuery.isEmpty) {
      return _index.map((item) => item.header).toList();
    }

    final results = <LockedNoteHeader>[];
    for (final item in _index) {
      if (item.normalizedTitle.contains(normalizedQuery) ||
          item.normalizedBody.contains(normalizedQuery)) {
        results.add(item.header);
      }
    }
    return results;
  }

  /// Purges in-memory index completely.
  void clear() {
    _index.clear();
  }
}
