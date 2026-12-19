import 'dart:convert';

import 'package:csv/csv.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:piggybank/models/category-type.dart';
import 'package:piggybank/models/category.dart';
import 'package:piggybank/models/csv_import_mapping.dart';
import 'package:piggybank/models/record.dart';
import 'package:piggybank/services/csv-category-style.dart';
import 'package:piggybank/services/database/database-interface.dart';
import 'package:piggybank/services/logger.dart';
import 'package:piggybank/services/profile-service.dart';
import 'package:piggybank/services/service-config.dart';
import 'package:uuid/uuid.dart';

/// Result of a CSV import operation.
class CsvImportResult {
  final int imported;
  final int skippedDuplicates;
  final int skippedErrors;
  final int totalRows;

  const CsvImportResult({
    required this.imported,
    required this.skippedDuplicates,
    required this.skippedErrors,
    required this.totalRows,
  });

  bool get isSuccess => imported > 0;
  bool get wasAlreadyImported => imported == 0 && skippedDuplicates > 0;
}

/// Preview generated from a CSV before import.
class CsvImportPreview {
  final Record? sampleRecord;
  final Map<String, String>? sampleCsvRow;
  final int totalParsableRows;
  final int unparseableRows;
  final List<String> uniqueCategories;
  final List<Category> categoryPreviews;
  final List<String> uniqueTags;
  final List<String> uniqueWallets;
  final DateTime? earliestDate;
  final DateTime? latestDate;
  final List<String> warnings;
  final List<({int row, bool invalidAmount, bool invalidDate})> invalidRows;
  final String income;
  final String expenses;
  final String net;
  final int zeroAmountRows;

  const CsvImportPreview({
    this.sampleRecord,
    this.sampleCsvRow,
    required this.totalParsableRows,
    required this.unparseableRows,
    required this.uniqueCategories,
    this.categoryPreviews = const [],
    required this.uniqueTags,
    this.uniqueWallets = const [],
    this.earliestDate,
    this.latestDate,
    this.warnings = const [],
    this.invalidRows = const [],
    this.income = '0',
    this.expenses = '0',
    this.net = '0',
    this.zeroAmountRows = 0,
  });
}

/// Result of parsing a CSV string.
class CsvParseResult {
  final List<String> headers;
  final List<Map<String, String>> rows;

  const CsvParseResult(this.headers, this.rows);
}

/// Service for parsing, mapping, and importing records from CSV data.
///
/// Validates rows and commits the selected import as one SQLite operation.
class CsvImportService {
  static final _logger = Logger.withClass(CsvImportService);

  /// Supported date formats for parsing (ordered by likelihood).
  static const _dateFormats = [
    'yyyy-MM-dd HH:mm:ss',
    'dd/MM/yyyy HH:mm:ss',
    'MM/dd/yyyy HH:mm:ss',
    'dd-MM-yyyy HH:mm:ss',
    'dd.MM.yyyy HH:mm:ss',
    'yyyy/MM/dd HH:mm:ss',
    'yyyy-MM-dd',
    'dd/MM/yyyy',
    'MM/dd/yyyy',
    'dd-MM-yyyy',
    'dd.MM.yyyy',
    'yyyy/MM/dd',
    'yyyyMMdd',
  ];

  // ---------------------------------------------------------------------------
  // Parsing
  // ---------------------------------------------------------------------------

  /// Parses raw CSV content into a [CsvParseResult] with header names and row maps.
  ///
  /// The [content] is assumed to be UTF-8 with an optional BOM prefix.
  /// Each row is a `Map<String, String>` keyed by the (trimmed) header name.
  static CsvParseResult parseCsv(String content) {
    _logger.debug('Parsing CSV content (${content.length} chars)');

    // Strip optional BOM
    if (content.startsWith('\uFEFF')) {
      content = content.substring(1);
    }

    // Normalise line endings so \r\n works with eol: '\n'
    content = content.replaceAll('\r\n', '\n');

    final delimiter = _detectDelimiter(content);

    final codec = Csv(fieldDelimiter: delimiter, dynamicTyping: false);
    final List<List<dynamic>> raw = codec.decode(content);

    if (raw.isEmpty) {
      _logger.warning('CSV parsing produced 0 rows');
      return CsvParseResult([], []);
    }

    // Normalise headers — trim whitespace, use original case
    final rawHeaders = raw.first.map((h) => h.toString().trim()).toList();
    final headers = rawHeaders.where((h) => h.isNotEmpty).toList();
    if (headers.toSet().length != headers.length) {
      throw const FormatException('CSV contains duplicate column headers.');
    }

    if (headers.isEmpty) {
      _logger.warning('CSV has no valid headers after normalisation');
      return CsvParseResult(headers, []);
    }

    final rows = <Map<String, String>>[];
    int skippedEmpty = 0;
    for (int i = 1; i < raw.length; i++) {
      final row = raw[i];
      if (row.every((cell) => cell.toString().trim().isEmpty)) {
        skippedEmpty++;
        continue; // skip completely empty rows
      }
      final map = <String, String>{};
      for (int j = 0; j < rawHeaders.length; j++) {
        if (rawHeaders[j].isNotEmpty) {
          map[rawHeaders[j]] = j < row.length ? row[j].toString().trim() : '';
        }
      }
      rows.add(map);
    }

    _logger.info(
      'Parsed ${rows.length} data rows ($skippedEmpty empty skipped) '
      'with ${headers.length} columns (delimiter: "${delimiter}")',
    );
    return CsvParseResult(headers, rows);
  }

  /// Counts delimiters in the header, ignoring quoted cells.
  static String _detectDelimiter(String content) {
    final counts = <String, int>{',': 0, ';': 0, '\t': 0};
    var quoted = false;
    for (var i = 0; i < content.length; i++) {
      final char = content[i];
      if (char == '"') quoted = !quoted;
      if (quoted) continue;
      if (char == '\n') break;
      if (counts.containsKey(char)) {
        counts[char] = counts[char]! + 1;
      }
    }
    // Return the delimiter with the highest count, default to comma
    final best = counts.entries.reduce((a, b) => a.value > b.value ? a : b);
    return best.value > 0 ? best.key : ',';
  }

  // ---------------------------------------------------------------------------
  // Auto-mapping
  // ---------------------------------------------------------------------------

  /// Automatically maps CSV columns to Oinkoin fields using heuristics
  /// matching the Python script's logic.
  static CsvImportMapping autoMap(List<String> headers) {
    final lower = headers.map((h) => h.toLowerCase()).toList();

    String? findExact(List<String> candidates) {
      for (final c in candidates) {
        final idx = lower.indexOf(c);
        if (idx != -1) return headers[idx];
      }
      return null;
    }

    String? findContaining(List<String> candidates) {
      for (int i = 0; i < lower.length; i++) {
        for (final c in candidates) {
          if (lower[i].contains(c)) return headers[i];
        }
      }
      return null;
    }

    return CsvImportMapping(
      titleColumn: findExact(['title', 'name', '標題']),
      valueColumn:
          findExact(['金額']) ?? findContaining(['money', 'amount', 'value']),
      datetimeColumn:
          findExact(['日期', '日期時間']) ??
          findContaining(['date', 'time', 'timestamp']),
      categoryColumn: findExact(['category', 'categoria', '分類', '類別']),
      descriptionColumn:
          findExact(['備註', '說明']) ??
          findContaining(['description', 'note', 'memo']),
      tagsColumn:
          findExact(['標籤']) ?? findContaining(['tags', 'tag', 'labels']),
      walletColumn:
          findExact(['錢包', '帳戶']) ?? findContaining(['wallet', 'account']),
      typeColumn: findExact(['type', 'category_type', '收支']),
    );
  }

  // ---------------------------------------------------------------------------
  // Value parsing
  // ---------------------------------------------------------------------------

  /// Parses a monetary string value into a double.
  ///
  /// Handles currency symbols, thousand separators, and locale-aware decimal
  /// separators (period vs comma) by detecting which format the string uses.
  static double? parseMoney(String? value) {
    final normalized = _normalizeMoney(value);
    return normalized == null ? null : double.tryParse(normalized);
  }

  static String? _normalizeMoney(String? value) {
    if (value == null) return null;
    final valStr = value.trim();
    if (valStr.isEmpty) return null;

    // Handle negative values in parentheses e.g. "(50.00)" — check BEFORE stripping
    if (valStr.startsWith('(') && valStr.endsWith(')')) {
      final inner = valStr.substring(1, valStr.length - 1).trim();
      final innerClean = inner.replaceAll(RegExp(r'[^\d,.\-]'), '');
      return innerClean.isEmpty ? null : _normalizeMoney('-$innerClean');
    }

    // Strip everything except digits, comma, period, and leading minus
    var clean = valStr.replaceAll(RegExp(r'[^\d,.\-]'), '');

    if (clean.isEmpty) return null;

    // Determine which is the decimal separator:
    // If both comma and period present, the one that appears last is decimal.
    if (clean.contains(',') && clean.contains('.')) {
      final lastComma = clean.lastIndexOf(',');
      final lastDot = clean.lastIndexOf('.');
      if (lastDot > lastComma) {
        // period is decimal → strip commas (thousands)
        clean = clean.replaceAll(',', '');
      } else {
        // comma is decimal → strip periods (thousands)
        clean = clean.replaceAll('.', '').replaceAll(',', '.');
      }
    } else if (clean.contains(',')) {
      // Only comma present
      // If it's at position -3 (e.g. "100,00"), treat as decimal
      if (clean.length - clean.lastIndexOf(',') <= 3 &&
          clean.indexOf(',') == clean.lastIndexOf(',')) {
        clean = clean.replaceAll(',', '.');
      } else {
        // Otherwise treat as thousands separator and remove
        clean = clean.replaceAll(',', '');
      }
    } else if (clean.contains('.')) {
      // Only period present — apply same heuristic as comma:
      // if there are >3 digits after the last period (e.g. "1.000"),
      // or multiple periods (e.g. "1.000.000"), treat as thousands
      // separator and remove; otherwise it's the decimal separator.
      if (clean.length - clean.lastIndexOf('.') > 3 ||
          clean.indexOf('.') != clean.lastIndexOf('.')) {
        clean = clean.replaceAll('.', '');
      }
      // Otherwise, period is already the decimal separator — leave as-is.
    }

    final amount = double.tryParse(clean);
    return amount != null && amount.isFinite ? clean : null;
  }

  /// Parses a date/time string into UTC milliseconds-since-epoch.
  ///
  /// Supports ISO 8601, common slash/dash/dot date formats, Unix timestamps
  /// in seconds and milliseconds.
  static int? parseToMs(String? value) {
    if (value == null) return null;
    final valStr = value.trim();
    if (valStr.isEmpty) return null;

    // Try explicit date formats first (before plain number)
    for (final fmt in _dateFormats) {
      final parsed = _tryParseFormat(valStr, fmt);
      if (parsed != null) {
        return parsed;
      }
    }

    // Try plain number (Unix timestamp) after named formats
    final numVal = double.tryParse(valStr);
    if (numVal != null && numVal.isFinite) {
      final milliseconds = numVal.abs() < 10000000000 ? numVal * 1000 : numVal;
      if (milliseconds.abs() <= 8640000000000000) return milliseconds.round();
    }

    // DateTime.tryParse normalizes out-of-range components.
    final isoDate = RegExp(r'^(\d{4})-(\d{2})-(\d{2})(?:[T ]|$)')
        .firstMatch(valStr);
    if (isoDate != null) {
      final day = int.parse(isoDate[3]!);
      final month = int.parse(isoDate[2]!);
      final date = DateTime.utc(int.parse(isoDate[1]!), month, day);
      if (date.month != month || date.day != day) return null;
    }
    final dt = DateTime.tryParse(valStr);
    if (dt != null) {
      // Interpret as local time in the user's timezone, then convert to UTC
      final location = tz.getLocation(ServiceConfig.localTimezone);
      final local = tz.TZDateTime(
        location,
        dt.year,
        dt.month,
        dt.day,
        dt.hour,
        dt.minute,
        dt.second,
        dt.millisecond,
      );
      final ms = local.toUtc().millisecondsSinceEpoch;
      return ms;
    }

    return null;
  }

  /// Splits a date string according to format character positions.
  /// For example, format 'yyyyMMdd' splits '20240115' into [2024, 01, 15].
  static List<String> _splitByFormat(String dateStr, String format) {
    // Count consecutive identical format chars
    final groups = <_FmtGroup>[];
    int i = 0;
    while (i < format.length) {
      final char = format[i];
      int j = i;
      while (j < format.length && format[j] == char) j++;
      groups.add(_FmtGroup(char, j - i));
      i = j;
    }
    final result = <String>[];
    int pos = 0;
    for (final g in groups) {
      final len = g.len.clamp(0, dateStr.length - pos);
      result.add(dateStr.substring(pos, pos + len));
      pos += len;
    }
    return result;
  }

  /// Attempts to parse [value] according to [format] and returns milliseconds
  /// since epoch, or null on failure.
  static int? _tryParseFormat(String value, String format) {
    try {
      final parts = _splitDateTime(value);
      final dateStr = parts[0];
      final timeStr = parts.length > 1 ? parts[1] : '00:00:00';

      final dateParts = _splitDate(dateStr, format);
      if (dateParts == null) return null;

      final timeParts = timeStr.split(':');
      final hour = timeParts.isNotEmpty ? int.tryParse(timeParts[0]) ?? 0 : 0;
      final minute = timeParts.length > 1 ? int.tryParse(timeParts[1]) ?? 0 : 0;
      final second = timeParts.length > 2 ? int.tryParse(timeParts[2]) ?? 0 : 0;

      // Interpret as local time in the user's timezone, then convert to UTC
      final location = tz.getLocation(ServiceConfig.localTimezone);
      final dt = tz.TZDateTime(
        location,
        dateParts[0],
        dateParts[1],
        dateParts[2],
        hour,
        minute,
        second,
      ).toUtc();
      return dt.millisecondsSinceEpoch;
    } catch (_) {
      return null;
    }
  }

  static List<String> _splitDateTime(String value) {
    // Split on space or 'T'
    final tIdx = value.indexOf('T');
    if (tIdx != -1) {
      return [value.substring(0, tIdx), value.substring(tIdx + 1)];
    }
    return value.split(' ');
  }

  static List<int>? _splitDate(String dateStr, String format) {
    // Determine order from format string
    final yIdx = format.indexOf('y');
    final mIdx = format.indexOf('M');
    final dIdx = format.indexOf('d');

    if (yIdx == -1 || mIdx == -1 || dIdx == -1) return null;

    // Try splitting by common separators first
    var parts = dateStr.split(RegExp(r'[/\-.]'));

    // If no separators found in the date string AND the format has no
    // separators (e.g., yyyyMMdd), split by format group lengths.
    if (parts.length == 1 && dateStr.length >= 6) {
      final formatHasOnlyAlpha = !format.contains(RegExp(r'[^a-zA-Z]'));
      if (formatHasOnlyAlpha) {
        parts = _splitByFormat(dateStr, format);
      }
    }

    if (parts.length < 3) return null;

    // Build order list: (index, type)
    final orderIndices = <int>[yIdx, mIdx, dIdx];
    final orderTypes = <String>['y', 'm', 'd'];
    // Sort by index (simple bubble sort for 3 elements)
    for (int i = 0; i < 2; i++) {
      for (int j = i + 1; j < 3; j++) {
        if (orderIndices[i] > orderIndices[j]) {
          final tmpIdx = orderIndices[i];
          orderIndices[i] = orderIndices[j];
          orderIndices[j] = tmpIdx;
          final tmpType = orderTypes[i];
          orderTypes[i] = orderTypes[j];
          orderTypes[j] = tmpType;
        }
      }
    }

    int year = 0, month = 0, day = 0;
    for (int i = 0; i < 3 && i < parts.length; i++) {
      final val = int.tryParse(parts[i]);
      if (val == null) return null;
      switch (orderTypes[i]) {
        case 'y':
          year = val >= 100 ? val : 2000 + val;
          break;
        case 'm':
          month = val;
          break;
        case 'd':
          day = val;
          break;
      }
    }

    if (year < 1 || month < 1 || month > 12 || day < 1 || day > 31) {
      return null;
    }

    final check = DateTime.utc(year, month, day);
    if (check.month != month || check.day != day) return null;
    return [year, month, day];
  }

  // ---------------------------------------------------------------------------
  // Preview
  // ---------------------------------------------------------------------------

  /// Builds a preview from the parsed CSV and mapping.
  static CsvImportPreview buildPreview(
    List<Map<String, String>> rows,
    CsvImportMapping mapping,
  ) {
    final checked = _checkRows(rows, mapping);
    final categories = <String, Category>{};
    final tags = <String>{};
    final wallets = <String>{};
    final totals = _CsvTotals();
    DateTime? earliest;
    DateTime? latest;
    var zeroCount = 0;

    for (final entry in checked.valid) {
      final record = entry.record;
      final date = record.utcDateTime;
      if (earliest == null || date.isBefore(earliest)) earliest = date;
      if (latest == null || date.isAfter(latest)) latest = date;
      final category = record.category!;
      categories.putIfAbsent(category.name!, () => category);
      tags.addAll(record.tags);
      if (entry.walletName.isNotEmpty) wallets.add(entry.walletName);
      if (record.value == 0) zeroCount++;
      totals.add(entry.amount);
    }

    final sample = checked.valid.firstOrNull;
    final categoryNames = categories.keys.toList()..sort();
    return CsvImportPreview(
      sampleRecord: sample?.record,
      sampleCsvRow: sample == null ? null : Map.of(rows[sample.sourceRow - 1]),
      totalParsableRows: checked.valid.length,
      unparseableRows: checked.invalid.length,
      uniqueCategories: categoryNames,
      categoryPreviews: [for (final name in categoryNames) categories[name]!],
      uniqueTags: tags.toList()..sort(),
      uniqueWallets: wallets.toList()..sort(),
      earliestDate: earliest,
      latestDate: latest,
      warnings: [
        if (!mapping.hasMinimumMapping) 'Amount and Date/Time columns must be mapped for records to be imported.',
        if (checked.invalid.isNotEmpty)
          '${checked.invalid.length} row(s) could not be parsed and will be skipped.',
        if (checked.valid.isEmpty)
          'No records can be imported with the current mapping.',
      ],
      invalidRows: checked.invalid,
      income: totals.format(totals.income),
      expenses: totals.format(totals.expenses),
      net: totals.format(totals.income - totals.expenses),
      zeroAmountRows: zeroCount,
    );
  }

  /// Checks the whole source independently of the selected mapping. Each
  /// occurrence within a file can carry a different transaction UUID.
  static Future<CsvImportResult> importRecords(
    List<Map<String, String>> rows,
    CsvImportMapping mapping, {
    DatabaseInterface? database,
    void Function(double progress)? onProgress,
    bool allowRepeat = false,
    int? targetProfileId,
  }) async {
    final db = database ?? ServiceConfig.database;
    final profileId =
        targetProfileId ?? ProfileService.instance.activeProfileId;
    final checked = _checkRows(rows, mapping);
    final entries = [
      for (final entry in checked.valid)
        (
          record: entry.record,
          walletName: entry.walletName,
          sourceRow: entry.sourceRow,
        ),
    ];
    onProgress?.call(0.5);

    var committed = false;
    if (entries.isNotEmpty) {
      final canonicalSource = jsonEncode([
        for (final row in rows)
          [
            for (final key in row.keys.toList()..sort()) [key, row[key]],
          ],
      ]);
      final fingerprint = Uuid().v5(
        'cfc0201b-a329-46e6-9c61-731059607fb6',
        canonicalSource,
      );
      committed = await db.addCsvImportBatch(
        entries,
        fingerprint: fingerprint,
        profileId: profileId,
        allowRepeat: allowRepeat,
      );
    }

    return CsvImportResult(
      imported: committed ? entries.length : 0,
      skippedDuplicates: committed ? 0 : entries.length,
      skippedErrors: checked.invalid.length,
      totalRows: rows.length,
    );
  }

  static ({
    List<({Record record, String walletName, int sourceRow, String amount})>
    valid,
    List<({int row, bool invalidAmount, bool invalidDate})> invalid,
  })
  _checkRows(List<Map<String, String>> rows, CsvImportMapping mapping) {
    final valid =
        <({Record record, String walletName, int sourceRow, String amount})>[];
    final invalid = <({int row, bool invalidAmount, bool invalidDate})>[];
    for (var i = 0; i < rows.length; i++) {
      final row = rows[i];
      final amount = _normalizeMoney(row[mapping.valueColumn]);
      final date = parseToMs(row[mapping.datetimeColumn]);
      if (amount == null || date == null) {
        invalid.add((
          row: i + 1,
          invalidAmount: amount == null,
          invalidDate: date == null,
        ));
        continue;
      }
      valid.add((
        record: _makeRecord(row, mapping, double.parse(amount), date),
        walletName: row[mapping.walletColumn]?.trim() ?? '',
        sourceRow: i + 1,
        amount: amount,
      ));
    }
    return (valid: valid, invalid: invalid);
  }

  /// Converts a parsed CSV row for the mapping screen's sample.
  static Record rowToRecord(
    Map<String, String> row,
    CsvImportMapping mapping, {
    int? walletId,
  }) {
    final record = _makeRecord(
      row,
      mapping,
      parseMoney(row[mapping.valueColumn]) ?? 0,
      parseToMs(row[mapping.datetimeColumn]) ??
          DateTime.now().millisecondsSinceEpoch,
    );
    record.walletId = walletId;
    return record;
  }

  static Record _makeRecord(
    Map<String, String> row,
    CsvImportMapping mapping,
    double value,
    int dateMs,
  ) {
    final categoryName = row[mapping.categoryColumn]?.trim();
    final sourceType = row[mapping.typeColumn]?.trim().toLowerCase();
    final zeroExpense =
        sourceType == 'expense' || sourceType == '支出' || sourceType == '0';
    final category = CsvCategoryStyle.create(
      categoryName == null || categoryName.isEmpty
          ? 'Uncategorized'
          : categoryName,
      value < 0 || (value == 0 && zeroExpense)
          ? CategoryType.expense
          : CategoryType.income,
    );

    return Record(
      value,
      row[mapping.titleColumn] ?? '',
      category,
      DateTime.fromMillisecondsSinceEpoch(dateMs, isUtc: true),
      description: row[mapping.descriptionColumn],
      timeZoneName: ServiceConfig.localTimezone,
      tags: _splitTags(row[mapping.tagsColumn]).toSet(),
    );
  }

  /// Splits a raw tags string by semicolon or comma.
  static List<String> _splitTags(String? raw) {
    if (raw == null || raw.trim().isEmpty) return [];
    return raw
        .split(RegExp(r'[;,]'))
        .map((t) => t.trim())
        .where((t) => t.isNotEmpty)
        .toList();
  }

}

/// Sums the decimal source amounts without rounding the import preview.
class _CsvTotals {
  BigInt income = BigInt.zero;
  BigInt expenses = BigInt.zero;
  int _scale = 0;

  void add(String amount) {
    final pieces = amount.split('.');
    final decimals = pieces.length == 2 ? pieces[1].length : 0;
    if (decimals > _scale) {
      final factor = BigInt.from(10).pow(decimals - _scale);
      income *= factor;
      expenses *= factor;
      _scale = decimals;
    }
    final leadingSign = amount.startsWith('-') ? '-' : '';
    final digits = amount.replaceAll(RegExp(r'[^0-9]'), '');
    final units =
        BigInt.parse('$leadingSign$digits') *
        BigInt.from(10).pow(_scale - decimals);
    if (units.isNegative) {
      expenses -= units;
    } else {
      income += units;
    }
  }

  String format(BigInt units) {
    if (_scale == 0) return units.toString();
    final digits = units.abs().toString().padLeft(_scale + 1, '0');
    final split = digits.length - _scale;
    final whole = digits.substring(0, split);
    final fraction = digits.substring(split).replaceFirst(RegExp(r'0+$'), '');
    final sign = units.isNegative ? '-' : '';
    return fraction.isEmpty ? '$sign$whole' : '$sign$whole.$fraction';
  }
}

/// Internal helper for splitting date strings by format groups.
class _FmtGroup {
  final String char;
  final int len;
  const _FmtGroup(this.char, this.len);
}
