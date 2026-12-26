import 'dart:math';

import 'package:flutter/material.dart';
import 'package:i18n_extension/i18n_extension.dart' show I18n;
import 'package:piggybank/components/astra-controls.dart';
import 'package:piggybank/components/category_icon_circle.dart';
import 'package:piggybank/i18n.dart';
import 'package:piggybank/models/category-type.dart';
import 'package:piggybank/models/category.dart';
import 'package:piggybank/services/database/database-interface.dart';
import 'package:piggybank/services/logger.dart';
import 'package:piggybank/services/service-config.dart';
import 'package:piggybank/services/sticker-catalog.dart';
import 'package:piggybank/theme/astra-colors.dart';

/// Creates a category or edits an existing one, and pops with the saved
/// [Category] (null when nothing was saved).
///
/// The picture follows the name until the user picks one. Categories that
/// still use an older icon keep it unless another picture is chosen.
class CategoryEditorPage extends StatefulWidget {
  const CategoryEditorPage({super.key, this.category, this.type});

  final Category? category;
  final CategoryType? type;

  @override
  State<CategoryEditorPage> createState() => _CategoryEditorPageState();
}

class _CategoryEditorPageState extends State<CategoryEditorPage> {
  static final _logger = Logger.withContext('CategoryEditorPage');
  static const _maxNameLength = 30;

  final DatabaseInterface _database = ServiceConfig.database;
  late final TextEditingController _name = TextEditingController(
    text: widget.category?.name ?? '',
  );
  final _badgeText = TextEditingController();

  late CategoryType _type =
      widget.category?.categoryType ?? widget.type ?? CategoryType.expense;

  /// Picture picked by the user; null follows the name or the old icon.
  String? _picked;

  /// Index in [StickerCatalog.groups], -1 for all, -2 for text badges.
  int _group = -1;
  int _badgeColor = 4;
  String? _error;
  bool _saving = false;

  bool get _editing => widget.category != null;

  @override
  void initState() {
    super.initState();
    final badge = StickerCatalog.parseBadge(widget.category?.iconEmoji);
    if (badge != null) {
      _group = -2;
      _badgeText.text = badge.text;
      _badgeColor = StickerCatalog.badgeColors.indexOf(badge.color);
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _badgeText.dispose();
    super.dispose();
  }

  /// What `icon_emoji` will hold; null keeps the old icon of [widget.category].
  String? get _iconValue {
    if (_picked != null) return _picked;
    if (_editing) return widget.category!.iconEmoji;
    return StickerCatalog.defaultFor(_name.text);
  }

  String get _badge => StickerCatalog.badgeText(
    _badgeText.text.trim().isEmpty ? _name.text : _badgeText.text,
  );

  void _pickBadge([int? color]) => setState(() {
    if (color != null) _badgeColor = color;
    if (_badge.isNotEmpty) {
      _picked = StickerCatalog.badgeValue(_badgeColor, _badge);
    }
  });

  Future<void> _save() async {
    if (_saving) return;
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Please enter the category name'.i18n);
      return;
    }
    setState(() => _saving = true);
    try {
      final old = widget.category;
      if (old == null || old.name != name) {
        final existing = await _database.getCategory(name, _type);
        if (existing != null) {
          if (old == null && existing.isArchived) {
            // Same name as an archived category: bring that one back, with its
            // records, instead of failing or creating a lookalike.
            await _database.archiveCategory(name, _type, false);
            existing.isArchived = false;
            if (mounted) Navigator.pop(context, existing);
            return;
          }
          if (mounted) {
            setState(() => _error = 'This category already exists'.i18n);
          }
          return;
        }
      }
      final icon = _iconValue;
      final category = Category(
        name,
        categoryType: _type,
        color: old?.color,
        iconEmoji: icon,
        iconCodePoint: icon == null ? old?.iconCodePoint : null,
        lastUsed: old?.lastUsed,
        recordCount: old?.recordCount,
        isArchived: old?.isArchived ?? false,
        sortOrder: old?.sortOrder ?? await _nextSortOrder(),
      );
      if (old == null) {
        await _database.addCategory(category);
      } else {
        await _database.updateCategory(old.name, old.categoryType, category);
      }
      if (mounted) Navigator.pop(context, category);
    } catch (e, st) {
      _logger.handle(e, st, 'Could not save the category');
      if (mounted) setState(() => _error = 'Could not save'.i18n);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// The end of the list once the user has arranged it, otherwise 0.
  Future<int> _nextSortOrder() async {
    final orders = [
      for (final category in await _database.getAllCategories())
        if (category!.categoryType == _type) category.sortOrder ?? 0,
    ];
    final last = orders.fold(0, max);
    return last == 0 ? 0 : last + 1;
  }

  Future<bool> _confirm({
    required String title,
    String? body,
    required String action,
    bool destructive = false,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: body == null ? null : Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text('Cancel'.i18n),
          ),
          TextButton(
            style: destructive
                ? TextButton.styleFrom(
                    foregroundColor: Theme.of(context).colorScheme.error,
                  )
                : null,
            onPressed: () => Navigator.pop(context, true),
            child: Text(action),
          ),
        ],
      ),
    );
    return confirmed == true;
  }

  Future<void> _toggleArchive() async {
    final category = widget.category!;
    final archive = !category.isArchived;
    if (!await _confirm(
      title: archive
          ? 'Do you really want to archive the category?'.i18n
          : 'Do you really want to unarchive the category?'.i18n,
      body: archive
          ? 'Archiving the category you will NOT remove the associated records'
                .i18n
          : null,
      action: archive ? 'Archive'.i18n : 'Unarchive'.i18n,
    )) {
      return;
    }
    await _database.archiveCategory(
      category.name!,
      category.categoryType!,
      archive,
    );
    category.isArchived = archive;
    if (mounted) Navigator.pop(context, category);
  }

  Future<void> _delete() async {
    final category = widget.category!;
    if (!await _confirm(
      title: 'Do you really want to delete the category?'.i18n,
      body:
          'Deleting the category you will remove all the associated records'
              .i18n,
      action: 'Delete'.i18n,
      destructive: true,
    )) {
      return;
    }
    await _database.deleteCategory(category.name, category.categoryType);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final colors = AstraColors.of(context);
    return Scaffold(
      appBar: AppBar(
        leading: const CloseButton(),
        title: Text(_editing ? 'Edit category'.i18n : 'New category'.i18n),
        actions: [
          if (_editing)
            PopupMenuButton<VoidCallback>(
              onSelected: (action) => action(),
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: _toggleArchive,
                  child: Text(
                    widget.category!.isArchived
                        ? 'Unarchive'.i18n
                        : 'Archive'.i18n,
                  ),
                ),
                PopupMenuItem(value: _delete, child: Text('Delete'.i18n)),
              ],
            ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: CustomScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                  sliver: SliverToBoxAdapter(child: _header(colors)),
                ),
                if (_group == -2) ..._badgeSlivers(colors) else ..._pictures(),
                const SliverToBoxAdapter(child: SizedBox(height: 16)),
              ],
            ),
          ),
          BottomActions(
            children: [
              FilledButton(
                onPressed: _saving ? null : _save,
                child: Text(_editing ? 'Save'.i18n : 'Add and use'.i18n),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _header(AstraColors colors) {
    final matched =
        !_editing &&
        _picked == null &&
        StickerCatalog.suggestionsFor(_name.text).isNotEmpty;
    final labels = StickerCatalog.groupLabels;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!_editing) ...[
          SegmentedPill<CategoryType>(
            options: {
              CategoryType.expense: 'Expense'.i18n,
              CategoryType.income: 'Income'.i18n,
            },
            selected: _type,
            onSelected: (type) => setState(() => _type = type),
          ),
          const SizedBox(height: 14),
        ],
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 84,
              height: 84,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: colors.accentSoft,
                borderRadius: BorderRadius.circular(20),
              ),
              child: CategoryIconCircle(
                categoryName: widget.category?.name,
                iconEmoji: _iconValue,
                iconDataFromDefaultIconSet: widget.category?.icon,
                backgroundColor: widget.category?.color,
                circleSize: 60,
                mainIconSize: 28,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: TextField(
                controller: _name,
                autofocus: !_editing,
                maxLength: _maxNameLength,
                textInputAction: TextInputAction.done,
                onChanged: (_) => setState(() => _error = null),
                onSubmitted: (_) => FocusScope.of(context).unfocus(),
                decoration: InputDecoration(
                  hintText: 'Category name'.i18n,
                  errorText: _error,
                  counterText: '',
                  helperText: matched
                      ? 'Matched to the name, tap another to change'.i18n
                      : null,
                  helperMaxLines: 2,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.none,
          child: Row(
            children: [
              for (final (index, label) in [
                (-1, 'All'.i18n),
                (-2, 'Text'.i18n),
                for (final (i, label) in labels.indexed) (i, label),
              ])
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: PillButton(
                    label: label,
                    selected: _group == index,
                    onTap: () => setState(() => _group = index),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  List<Widget> _pictures() {
    final fits = StickerCatalog.suggestionsFor(_name.text);
    final labels = StickerCatalog.groupLabels;
    return [
      if (fits.isNotEmpty) ...[
        _sectionTitle('Fits “%s”'.i18n.fill([_name.text.trim()])),
        _grid(fits),
      ],
      for (final (i, (_, ids)) in StickerCatalog.groups.indexed)
        if (_group == -1 || _group == i) ...[
          _sectionTitle(labels[i]),
          _grid(ids),
        ],
    ];
  }

  Widget _sectionTitle(String text) => SliverPadding(
    padding: const EdgeInsets.fromLTRB(20, 14, 20, 6),
    sliver: SliverToBoxAdapter(
      child: Text(
        text,
        style: TextStyle(
          fontSize: 13.5,
          color: AstraColors.of(context).muted,
        ),
      ),
    ),
  );

  SliverGridDelegate get _gridDelegate =>
      const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 78,
        mainAxisExtent: 66,
        crossAxisSpacing: 6,
        mainAxisSpacing: 6,
      );

  Widget _tile({
    required bool selected,
    required String label,
    required VoidCallback onTap,
    required Widget child,
  }) {
    final colors = AstraColors.of(context);
    return Semantics(
      label: label,
      selected: selected,
      button: true,
      child: Material(
        color: selected ? colors.accentSoft : Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: selected
              ? BorderSide(color: colors.accent, width: 2)
              : BorderSide.none,
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Center(child: child),
        ),
      ),
    );
  }

  Widget _grid(List<String> ids) {
    final chinese = I18n.locale.languageCode == 'zh';
    final current = _picked == null && _editing
        ? StickerCatalog.shownBy(widget.category!)
        : StickerCatalog.parseSticker(_iconValue);
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      sliver: SliverGrid.builder(
        gridDelegate: _gridDelegate,
        itemCount: ids.length,
        itemBuilder: (_, i) => _tile(
          selected: ids[i] == current,
          label: StickerCatalog.nameFor(ids[i], chinese: chinese),
          onTap: () => setState(
            () => _picked = StickerCatalog.stickerValue(ids[i]),
          ),
          child: StickerImage(asset: StickerCatalog.assetFor(ids[i]), size: 46),
        ),
      ),
    );
  }

  List<Widget> _badgeSlivers(AstraColors colors) => [
    SliverPadding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
      sliver: SliverToBoxAdapter(
        child: TextField(
          controller: _badgeText,
          onChanged: (_) => _pickBadge(),
          decoration: InputDecoration(
            labelText: 'Character or emoji to show'.i18n,
            helperText: 'Empty uses the first character of the name'.i18n,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
          ),
        ),
      ),
    ),
    SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      sliver: SliverGrid.builder(
        gridDelegate: _gridDelegate,
        itemCount: StickerCatalog.badgeColors.length,
        itemBuilder: (_, i) => _tile(
          selected:
              i == _badgeColor && StickerCatalog.parseBadge(_iconValue) != null,
          label: '${'Color'.i18n} ${i + 1}',
          onTap: () => _pickBadge(i),
          child: BadgeImage(
            color: Color(StickerCatalog.badgeColors[i]),
            text: _badge,
            size: 46,
          ),
        ),
      ),
    ),
  ];
}
