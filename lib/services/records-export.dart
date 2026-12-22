import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:piggybank/helpers/records-utility-functions.dart';
import 'package:piggybank/i18n.dart';
import 'package:piggybank/models/record.dart';
import 'package:piggybank/records/components/pdf_export_sections_dialog.dart';
import 'package:piggybank/records/sankey-export-page.dart';
import 'package:piggybank/services/csv-service.dart';
import 'package:piggybank/services/logger.dart';
import 'package:piggybank/services/pdf-service.dart';
import 'package:piggybank/services/platform-file-service.dart';
import 'package:piggybank/services/profile-service.dart';
import 'package:piggybank/services/service-config.dart';

enum RecordsExport { csv, pdf, sankey }

/// Exports [records] of the period [from]–[to] in the chosen [format].
Future<void> exportRecords(
  BuildContext context,
  RecordsExport format, {
  required List<Record?> records,
  required DateTime from,
  required DateTime to,
}) async {
  final wallets = await ServiceConfig.database.getAllWallets(
    profileId: ProfileService.instance.activeProfileId,
  );
  final walletNames = {for (final w in wallets) w.id!: w.name};
  if (!context.mounted) return;
  switch (format) {
    case RecordsExport.csv:
      final csv = CSVExporter.createCSVFromRecordList(
        records,
        walletNames: walletNames,
      );
      await _share('csv', (file) => file.writeAsString(csv));
    case RecordsExport.pdf:
      // Let the user pick which sections to include before generating.
      final sections = await showDialog<Set<PdfSection>>(
        context: context,
        builder: (_) => const PdfExportSectionsDialog(),
      );
      if (sections == null || sections.isEmpty) return;
      final bytes = await PDFExporter.createPdfFromRecordList(
        records,
        from: from,
        to: to,
        walletNames: walletNames,
        walletCurrencyMap: buildWalletCurrencyMap(wallets),
        sections: sections,
      );
      await _share('pdf', (file) => file.writeAsBytes(bytes));
    case RecordsExport.sankey:
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => SankeyExportPage(
            records: records,
            wallets: wallets,
            from: from,
            to: to,
            walletsEnabled: ServiceConfig.walletsEnabled,
          ),
        ),
      );
  }
}

/// Hands a file with financial data to the share sheet. It lives in the cache
/// folder, and the previous export is removed first, so plain-text copies do
/// not pile up in the app's documents.
Future<void> _share(
  String extension,
  Future<Object?> Function(File) write,
) async {
  final cache = await getTemporaryDirectory();
  final folder = Directory(p.join(cache.path, 'astra_export'));
  if (await folder.exists()) await folder.delete(recursive: true);
  await folder.create(recursive: true);
  final file = File(p.join(folder.path, 'records.$extension'));
  await write(file);
  await PlatformFileService.shareOrSaveFile(
    filePath: file.path,
    suggestedName: 'astra_ledger_records.$extension',
  );
}

/// Overflow menu with the export formats.
class ExportMenuButton extends StatelessWidget {
  const ExportMenuButton({super.key, required this.onSelected});

  static final _logger = Logger.withContext('ExportMenuButton');

  final Future<void> Function(RecordsExport) onSelected;

  Future<void> _run(BuildContext context, RecordsExport format) async {
    try {
      await onSelected(format);
    } catch (e, st) {
      _logger.handle(e, st, 'Export failed');
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Something went wrong'.i18n)),
      );
    }
  }

  @override
  Widget build(BuildContext context) => PopupMenuButton<RecordsExport>(
    icon: Semantics(
      identifier: 'three-dots',
      child: const Icon(Icons.ios_share),
    ),
    tooltip: 'Export'.i18n,
    onSelected: (format) => _run(context, format),
    itemBuilder: (_) => [
      PopupMenuItem(value: RecordsExport.csv, child: Text('Export CSV'.i18n)),
      PopupMenuItem(value: RecordsExport.pdf, child: Text('Export PDF'.i18n)),
      PopupMenuItem(
        value: RecordsExport.sankey,
        child: Text('Export Sankey'.i18n),
      ),
    ],
  );
}
