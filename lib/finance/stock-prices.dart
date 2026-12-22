import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

/// Closing price of one symbol.
typedef Quote = ({String name, double price, DateTime day});

/// Closing prices from the open data of the two Taiwanese exchanges.
///
/// This is the only network access of the app. It happens when the user asks
/// for it, over HTTPS, to two fixed addresses. The complete price list of the
/// day is downloaded and searched on the device, so nobody learns which shares
/// the user holds, and nothing about the user is sent.
class StockPrices {
  const StockPrices({this.download = _download});

  /// Replaced in tests.
  final Future<Uint8List> Function(Uri address) download;

  /// Listed shares, then over-the-counter ones: address, and the field names
  /// of symbol, name and closing price. About 55 KB each.
  static final sources = [
    (
      Uri.https('openapi.twse.com.tw', '/v1/exchangeReport/STOCK_DAY_ALL'),
      ('Code', 'Name', 'ClosingPrice'),
    ),
    (
      Uri.https('www.tpex.org.tw', '/openapi/v1/tpex_mainboard_quotes'),
      ('SecuritiesCompanyCode', 'CompanyName', 'Close'),
    ),
  ];

  static const _timeout = Duration(seconds: 30);
  static const _maxBytes = 4 * 1024 * 1024;

  /// Prices of [symbols]; the ones that were not found are missing. The second
  /// exchange is only asked for what the first one does not list.
  Future<Map<String, Quote>> fetch(Set<String> symbols) async {
    final found = <String, Quote>{};
    for (final (address, fields) in sources) {
      final missing = symbols.difference(found.keys.toSet());
      if (missing.isEmpty) break;
      final bytes = await download(address).timeout(_timeout);
      found.addAll(await Isolate.run(() => parse(bytes, missing, fields)));
    }
    return found;
  }

  static Map<String, Quote> parse(
    Uint8List bytes,
    Set<String> symbols,
    (String, String, String) fields,
  ) {
    final rows = jsonDecode(utf8.decode(bytes));
    if (rows is! List) throw const FormatException('Unexpected price list');
    final (code, name, close) = fields;
    final quotes = <String, Quote>{};
    for (final row in rows) {
      if (row is! Map) continue;
      final symbol = '${row[code]}'.trim();
      if (!symbols.contains(symbol)) continue;
      final price = double.tryParse('${row[close]}'.replaceAll(',', '').trim());
      final day = parseDate('${row['Date']}');
      // A day without trades has no closing price: keep the previous one.
      if (price == null || !price.isFinite || price <= 0 || day == null) {
        continue;
      }
      final label = '${row[name] ?? ''}'.trim();
      quotes[symbol] = (
        name: label.length > 40 ? label.substring(0, 40) : label,
        price: price,
        day: day,
      );
    }
    return quotes;
  }

  /// `1151222` is 2026-12-22: the year counts from 1911.
  static DateTime? parseDate(String text) {
    final match = RegExp(r'^(\d{3})(\d{2})(\d{2})$').firstMatch(text.trim());
    if (match == null) return null;
    final [year, month, day] = [
      for (var i = 1; i <= 3; i++) int.parse(match[i]!),
    ];
    final date = DateTime(year + 1911, month, day);
    return date.month == month && date.day == day ? date : null;
  }

  static Future<Uint8List> _download(Uri address) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15)
      ..userAgent = 'AstraLedger';
    try {
      return await _read(client, address).timeout(_timeout);
    } finally {
      // Also ends a transfer that is still running after a timeout.
      client.close(force: true);
    }
  }

  static Future<Uint8List> _read(HttpClient client, Uri address) async {
    final request = await client.getUrl(address);
    // Another address would not be one of the two above.
    request.followRedirects = false;
    final response = await request.close();
    if (response.statusCode != HttpStatus.ok) {
      throw HttpException('Status ${response.statusCode}');
    }
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response) {
      bytes.add(chunk);
      if (bytes.length > _maxBytes) {
        throw const HttpException('The price list is too large');
      }
    }
    return bytes.takeBytes();
  }
}
