import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:piggybank/categories/categories-tab-page-edit.dart';
import 'package:piggybank/categories/categories-tab-page-view.dart';
import 'package:piggybank/categories/category-editor-page.dart';
import 'package:piggybank/components/astra-controls.dart';
import 'package:piggybank/components/category_icon_circle.dart';
import 'package:piggybank/finance/finance-items.dart';
import 'package:piggybank/finance/source-picker.dart';
import 'package:piggybank/helpers/date_picker_utils.dart';
import 'package:piggybank/helpers/datetime-utility-functions.dart';
import 'package:piggybank/helpers/intl-locale-utils.dart';
import 'package:piggybank/helpers/list-utility-functions.dart';
import 'package:piggybank/helpers/new-record-wallet.dart';
import 'package:piggybank/helpers/records-utility-functions.dart';
import 'package:piggybank/i18n.dart';
import 'package:piggybank/models/category-type.dart';
import 'package:piggybank/models/category.dart';
import 'package:piggybank/models/record.dart';
import 'package:piggybank/models/recurrent-period.dart';
import 'package:piggybank/models/recurrent-record-pattern.dart';
import 'package:piggybank/models/wallet.dart';
import 'package:piggybank/records/amount_selector/logic/amount-entry.dart';
import 'package:piggybank/records/components/amount-keypad.dart';
import 'package:piggybank/records/components/custom_interval_dialog.dart';
import 'package:piggybank/records/components/tag_selection_dialog.dart';
import 'package:piggybank/records/frequent-records.dart';
import 'package:piggybank/services/database/database-interface.dart';
import 'package:piggybank/services/logger.dart';
import 'package:piggybank/services/profile-service.dart';
import 'package:piggybank/services/service-config.dart';
import 'package:piggybank/services/sticker-catalog.dart';
import 'package:piggybank/settings/constants/preferences-keys.dart';
import 'package:piggybank/theme/astra-colors.dart';
import 'package:piggybank/wallets/wallet-picker-page.dart';
import 'package:reorderable_grid/reorderable_grid.dart';

/// Records an expense or income on one screen: amount, category, details.
///
/// Pops with true when at least one record was saved.
class AddRecordPage extends StatefulWidget {
  const AddRecordPage({
    super.key,
    this.type = CategoryType.expense,
    this.initialDate,
    this.initialAmount,
    this.initialTitle,
    this.initialAllocation,
  });

  final CategoryType type;

  /// Day to record on; the time stays "now". Null means today.
  final DateTime? initialDate;

  /// Filled in when the entry comes from somewhere else, such as a wish.
  final double? initialAmount;
  final String? initialTitle;

  /// See `Allocation`; null decides automatically.
  final String? initialAllocation;

  @override
  State<AddRecordPage> createState() => _AddRecordPageState();
}

class _AddRecordPageState extends State<AddRecordPage> {
  static final _logger = Logger.withContext('AddRecordPage');
  final DatabaseInterface _database = ServiceConfig.database;

  late CategoryType _type = widget.type;
  late final _amount = AmountEntry(decimalDigits: resolveDecimalDigits(null));

  List<Category>? _categories;
  final Map<CategoryType, Category> _selected = {};
  List<FrequentRecord> _frequent = const [];

  /// Local date and time picked by the user; null means the moment of saving.
  DateTime? _moment;
  late String _title = widget.initialTitle ?? '';
  String _note = '';
  Set<String> _tags = {};
  RecurrentPeriod? _repeat;
  CustomIntervalSelection? _customInterval;

  /// Null while loading, and when there is no choice to make.
  SourceContext? _sources;
  late String? _allocation = widget.initialAllocation;

  Wallet? _wallet;
  int _walletCount = 0;

  /// Room taken by the keypad and the buttons at the bottom.
  double _controlsHeight = 0;

  bool _saving = false;
  bool _savedAny = false;

  Category? get _category => _selected[_type];

  @override
  void initState() {
    super.initState();
    final day = widget.initialDate;
    if (day != null && !DateUtils.isSameDay(day, DateTime.now())) {
      final now = DateTime.now();
      _moment = DateTime(day.year, day.month, day.day, now.hour, now.minute);
    }
    if (widget.initialAmount case final amount?) _amount.setValue(amount);
    _load();
    _loadSources();
  }

  Future<void> _loadSources() async {
    try {
      final sources = await SourceContext.load();
      if (mounted) setState(() => _sources = sources);
    } catch (e, st) {
      // The entry can be saved without it.
      _logger.handle(e, st, 'Could not load the sources');
    }
  }

  Future<void> _pickSource() async {
    final picked = await _sources!.pick(
      context,
      expense: _type == CategoryType.expense,
      category: _category,
      selected: _allocation,
      day: _moment ?? DateTime.now(),
    );
    if (picked != null && mounted) {
      setState(() => _allocation = picked.source);
    }
  }

  Future<void> _load() async {
    final categories = (await _database.getAllCategories())
        .whereType<Category>()
        .where((category) => !category.isArchived)
        .toList();
    // The user's own order wins. Until they arrange a type, its most used
    // categories come first, so everyday ones need no scrolling.
    categories.sort((a, b) {
      final order = (a.sortOrder ?? 0).compareTo(b.sortOrder ?? 0);
      if (order != 0) return order;
      final used = (b.recordCount ?? 0).compareTo(a.recordCount ?? 0);
      return used != 0 ? used : a.name!.compareTo(b.name!);
    });
    if (!mounted) return;
    setState(() {
      _categories = categories;
      for (final type in CategoryType.values) {
        final current = _selected[type];
        final options = categories.where((c) => c.categoryType == type);
        if (options.isEmpty) {
          _selected.remove(type);
        } else if (current == null || !options.contains(current)) {
          _selected[type] = options.first;
        }
      }
    });
    await Future.wait([_loadWallet(), _loadFrequent()]);
  }

  Future<void> _loadWallet() async {
    if (!ServiceConfig.walletsEnabled) return;
    final wallets =
        (await _database.getAllWallets(
          profileId: ProfileService.instance.activeProfileId,
        )).where((w) => !w.isArchived && !w.isHidden).toList();
    final wallet = await initialWalletForNewRecord(_database, wallets);
    if (!mounted) return;
    setState(() {
      _walletCount = wallets.length;
      _setWallet(wallet);
    });
  }

  void _setWallet(Wallet? wallet) {
    _wallet = wallet;
    _amount.decimalDigits = resolveDecimalDigits(
      null,
      currencyCode: wallet?.currency,
    );
  }

  Future<void> _loadFrequent() async {
    final now = DateTime.now();
    final records = await _database.getAllRecordsInInterval(
      now.subtract(const Duration(days: 90)),
      now,
      profileId: ProfileService.instance.activeProfileId,
    );
    if (!mounted) return;
    setState(() => _frequent = frequentRecords(records.whereType<Record>()));
  }

  void _useFrequent(FrequentRecord frequent) => setState(() {
    _selected[_type] = frequent.category;
    _title = frequent.title;
    _amount.setValue(frequent.amount);
  });

  Future<void> _addCategory([(String, String)? starter]) async {
    if (starter != null) {
      final (name, sticker) = starter;
      final category =
          await _database.getCategory(name, _type) ??
          Category(
            name,
            categoryType: _type,
            iconEmoji: StickerCatalog.stickerValue(sticker),
          );
      if (category.isArchived) {
        await _database.archiveCategory(name, _type, false);
      } else if (!(_categories?.contains(category) ?? false)) {
        await _database.addCategory(category);
      }
      _selected[_type] = category;
    } else {
      final category = await Navigator.push<Category>(
        context,
        MaterialPageRoute(builder: (_) => CategoryEditorPage(type: _type)),
      );
      if (category == null) return;
      _type = category.categoryType!;
      _selected[_type] = category;
    }
    if (mounted) await _load();
  }

  /// Moves one of [options], the categories of the current type as shown.
  Future<void> _moveCategory(List<Category> options, int from, int to) async {
    final ordered = moveListItem(options, from, to);
    setState(() {
      for (final (i, category) in ordered.indexed) {
        category.sortOrder = i;
      }
      _categories = [
        ...ordered,
        for (final category in _categories!)
          if (!ordered.contains(category)) category,
      ];
    });
    try {
      await _database.resetCategoryOrderIndexes(ordered);
    } catch (e, st) {
      _logger.handle(e, st, 'Could not save the category order');
      if (mounted) _notify('Could not save'.i18n);
    }
  }

  Future<void> _editCategories() async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => TabCategories(initialType: _type)),
    );
    if (mounted) await _load();
  }

  Future<void> _save({required bool another}) async {
    if (_saving) return;
    final value = _amount.value;
    final category = _category;
    if (value == null || category == null) {
      _notify(
        category == null ? 'Add a category first'.i18n : 'Enter an amount'.i18n,
      );
      return;
    }
    setState(() => _saving = true);
    try {
      final profileId = ProfileService.instance.activeProfileId;
      final record = Record(
        _type == CategoryType.expense ? -value : value,
        _title.trim().isEmpty ? null : _title.trim(),
        category,
        (_moment ?? DateTime.now()).toUtc(),
        walletId: ServiceConfig.walletsEnabled
            ? _wallet?.id
            // With wallets off, records still go to the default wallet so
            // that turning the feature on later stays consistent.
            : (await _database.getDefaultWalletForProfile(profileId))?.id,
        profileId: profileId,
        description: _note.isEmpty ? null : _note,
        allocation: _allocation,
        tags: _tags,
      );
      final repeat = _repeat;
      if (repeat != null) {
        await _database.addRecurrentRecordPattern(
          RecurrentRecordPattern.fromRecord(
            record,
            repeat,
            customIntervalValue: _customInterval?.value,
            customIntervalUnit: _customInterval?.unit,
          ),
        );
      } else {
        await _database.addRecord(record);
      }
      _savedAny = true;
      final walletId = _wallet?.id;
      if (ServiceConfig.walletsEnabled &&
          walletId != null &&
          profileId != null) {
        await ServiceConfig.sharedPreferences?.setInt(
          PreferencesKeys.lastUsedWalletId(profileId),
          walletId,
        );
      }
      if (!mounted) return;
      if (!another) {
        Navigator.pop(context, true);
        return;
      }
      setState(() {
        _amount.clear();
        _title = '';
        _note = '';
        _tags = {};
        _repeat = null;
        _customInterval = null;
        _allocation = null;
      });
      _loadSources();
      _notify('Saved. Ready for the next one.'.i18n);
    } catch (e, st) {
      _logger.handle(e, st, 'Could not save the record');
      if (mounted) _notify('Could not save'.i18n);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _notify(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          duration: const Duration(seconds: 2),
          behavior: SnackBarBehavior.floating,
          // A message must not cover the keys that are needed next.
          margin: EdgeInsets.fromLTRB(16, 0, 16, _controlsHeight),
        ),
      );
  }

  void _close() => Navigator.pop(context, _savedAny);

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close();
      },
      child: Scaffold(
        resizeToAvoidBottomInset: false,
        appBar: AppBar(
          leading: CloseButton(onPressed: _close),
          title: Text('Add a new record'.i18n),
          actions: [
            if (ServiceConfig.walletsEnabled)
              TextButton(
                onPressed: () => Navigator.pushReplacement(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => CategoryTabPageView(
                      goToEditMovementPage: true,
                      initialTabIndex: 2,
                      initialDate: widget.initialDate,
                    ),
                  ),
                  result: true,
                ),
                child: Text('Transfer'.i18n),
              ),
          ],
        ),
        body: SafeArea(
          bottom: false,
          child: LayoutBuilder(
            builder: (context, box) {
              final wide = box.maxWidth > box.maxHeight;
              final keyHeight = wide
                  ? ((box.maxHeight - 100) / 4 - 6).clamp(34.0, 52.0)
                  : (box.maxHeight * .068).clamp(40.0, 54.0);
              _controlsHeight = 4 * (keyHeight + 6) + 84;
              final keypad = AmountKeypad(
                entry: _amount,
                onChanged: () => setState(() {}),
                keyHeight: keyHeight,
              );
              final buttons = BottomActions(
                children: [
                  OutlinedButton(
                    onPressed: _saving ? null : () => _save(another: true),
                    child: FittedBox(child: Text('Save and add another'.i18n)),
                  ),
                  FilledButton(
                    onPressed: _saving ? null : () => _save(another: false),
                    child: Text('Save'.i18n),
                  ),
                ],
              );
              final details = _details();
              final source = Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: SourceButton(label: _sourceLabel, onTap: _pickSource),
              );
              if (wide) {
                return Row(
                  children: [
                    Expanded(child: details),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          if (_sources != null) source,
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            child: keypad,
                          ),
                          buttons,
                        ],
                      ),
                    ),
                  ],
                );
              }
              return Column(
                children: [
                  Expanded(child: details),
                  if (_sources != null) source,
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: keypad,
                  ),
                  buttons,
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  String get _sourceLabel {
    final sources = _sources;
    if (sources == null) return '';
    final day = _moment ?? DateTime.now();
    return sources.describe(
      expense: _type == CategoryType.expense,
      source: _allocation ?? sources.automatic(_category, day),
      category: _category,
      amount: _amount.value ?? 0,
      day: day,
    );
  }

  Widget _details() => LayoutBuilder(
    builder: (context, box) {
      // Without room for a fixed row the details scroll, but still come first.
      return _detailsColumn(fixedChips: box.maxHeight >= 300);
    },
  );

  Widget _detailsColumn({required bool fixedChips}) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
          child: SegmentedPill<CategoryType>(
            options: {
              CategoryType.expense: 'Expense'.i18n,
              CategoryType.income: 'Income'.i18n,
            },
            selected: _type,
            onSelected: (type) => setState(() {
              if (type != _type) _allocation = null;
              _type = type;
            }),
          ),
        ),
        _amountRow(),
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) => CustomScrollView(
              slivers: [
                if (!fixedChips)
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    sliver: SliverToBoxAdapter(
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: _chips(),
                      ),
                    ),
                  ),
                ..._categorySlivers(box.maxWidth - 32),
              ],
            ),
          ),
        ),
        if (_amount.isEmpty && _title.isEmpty) _frequentRow(),
        if (fixedChips) _chipRow(),
      ],
    );
  }

  Widget _amountRow() {
    final colors = AstraColors.of(context);
    final value = _amount.value;
    final currency = _wallet?.currency ?? getDefaultCurrency();
    final shown = value ?? 0;
    final result = currency == null || currency.isEmpty
        ? getCurrencyValueString(shown, decimalDigits: _amount.decimalDigits)
        : formatCurrencyAmount(shown, currency);
    // While typing "12." or "12 +" the text follows the keys, not the result.
    final typed = _amount.hasOperator || _amount.expression.endsWith(
          getDecimalSeparator(),
        );
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 2),
      child: Row(
        children: [
          Expanded(
            flex: 2,
            child: Text(
              _category?.name ?? '',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 3,
            child: Semantics(
              liveRegion: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (typed)
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        _amount.expression,
                        style: TextStyle(fontSize: 15, color: colors.muted),
                      ),
                    ),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      result,
                      style: TextStyle(
                        fontSize: 44,
                        height: 1.2,
                        fontWeight: FontWeight.w800,
                        color: value == null
                            ? colors.muted.withValues(alpha: .6)
                            : colors.ink,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Heading and grid. The grid is part of the page's own scroll view, so
  /// dragging a category to the edge scrolls on to the hidden ones.
  List<Widget> _categorySlivers(double width) {
    final categories = _categories;
    final options = [
      for (final category in categories ?? <Category>[])
        if (category.categoryType == _type) category,
    ];
    final starters = categories != null && options.isEmpty
        ? StickerCatalog.startersFor(_type)
        : const <(String, String)>[];
    final grid = SliverGridDelegateWithFixedCrossAxisCount(
      crossAxisCount: (width / 88).floor().clamp(3, 8),
      mainAxisExtent: 84,
    );
    return [
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        sliver: SliverToBoxAdapter(
          child: _categoryHeading(starting: starters.isNotEmpty),
        ),
      ),
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
        sliver: options.isEmpty
            ? SliverGrid(
                gridDelegate: grid,
                delegate: SliverChildListDelegate([
                  for (final starter in starters)
                    _categoryTile(
                      starter.$1,
                      StickerImage(
                        asset: StickerCatalog.assetFor(starter.$2),
                        size: 42,
                      ),
                      selected: false,
                      onTap: () => _addCategory(starter),
                    ),
                ]),
              )
            : SliverReorderableGrid(
                key: ValueKey(_type),
                gridDelegate: grid,
                itemCount: options.length,
                onReorderStart: (_) => HapticFeedback.mediumImpact(),
                onReorder: (from, to) => _moveCategory(options, from, to),
                proxyDecorator: (child, _, __) => Material(
                  color: AstraColors.of(context).card,
                  elevation: 6,
                  borderRadius: BorderRadius.circular(16),
                  child: child,
                ),
                // Press and hold to move: a tap selects, a swipe scrolls.
                itemBuilder: (_, i) => ReorderableGridDelayedDragStartListener(
                  key: ValueKey(options[i].name),
                  index: i,
                  enabled: options.length > 1,
                  child: _optionTile(options[i]),
                ),
              ),
      ),
    ];
  }

  Widget _optionTile(Category category) => _categoryTile(
    category.name!,
    CategoryIconCircle(
      categoryName: category.name,
      iconEmoji: category.iconEmoji,
      iconDataFromDefaultIconSet: category.icon,
      backgroundColor: category.color,
      circleSize: 42,
    ),
    selected: category == _category,
    onTap: () => setState(() {
      _selected[_type] = category;
      // A stock belongs to a dividend, not to a salary.
      if (Allocation.stockOf(_allocation) != null) {
        _allocation = null;
      }
    }),
  );

  /// [starting] is true while only suggestions are shown.
  Widget _categoryHeading({required bool starting}) => Row(
    children: [
      Expanded(
        flex: starting ? 3 : 1,
        child: Padding(
          padding: const EdgeInsets.only(left: 4),
          child: Text(
            starting
                ? 'Tap the ones you use to add them'.i18n
                : 'Category'.i18n,
            style: TextStyle(
              fontSize: 13.5,
              color: AstraColors.of(context).muted,
            ),
          ),
        ),
      ),
      Expanded(
        flex: 3,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            if (_category != null)
              TextButton(
                onPressed: _editCategories,
                child: Text('Edit'.i18n),
              ),
            Flexible(
              child: TextButton.icon(
                onPressed: _addCategory,
                icon: const Icon(Icons.add, size: 18),
                label: Text('New category'.i18n),
              ),
            ),
          ],
        ),
      ),
    ],
  );

  Widget _categoryTile(
    String name,
    Widget picture, {
    required bool selected,
    required VoidCallback onTap,
  }) {
    final colors = AstraColors.of(context);
    return Semantics(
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
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              picture,
              const SizedBox(height: 3),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textScaler: MediaQuery.textScalerOf(
                    context,
                  ).clamp(maxScaleFactor: 1.3),
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _frequentRow() {
    final items = _frequent
        .where((item) => item.category.categoryType == _type)
        .take(6)
        .toList();
    if (items.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      height: 54,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
        itemCount: items.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (_, i) => PillButton(
          filled: true,
          label:
              '${items[i].title.isEmpty ? items[i].category.name : items[i].title} '
              '${formatDefaultCurrencyAmount(items[i].amount)}',
          leading: CategoryIconCircle(
            categoryName: items[i].category.name,
            iconEmoji: items[i].category.iconEmoji,
            iconDataFromDefaultIconSet: items[i].category.icon,
            backgroundColor: items[i].category.color,
            circleSize: 28,
            mainIconSize: 14,
          ),
          onTap: () => _useFrequent(items[i]),
        ),
      ),
    );
  }

  /// Always in view above the keypad, whatever the number of categories.
  Widget _chipRow() => SizedBox(
    height: 54,
    child: SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      child: Row(
        spacing: 8,
        children: [
          for (final chip in _chips())
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 200),
              child: chip,
            ),
        ],
      ),
    ),
  );

  List<Widget> _chips() => [
    PillButton(label: _momentLabel, onTap: _pickMoment),
    PillButton(
      label: _title.trim().isEmpty ? '＋ ${'Record name'.i18n}' : _title.trim(),
      onTap: _editTitle,
    ),
    PillButton(
      label: _note.isEmpty
          ? '＋ ${'Note'.i18n}'
          : _note.replaceAll(RegExp(r'\s+'), ' '),
      onTap: _editNote,
    ),
    PillButton(
      label: _repeat == null
          ? 'Repeat'.i18n
          : recurrentPeriodDisplayString(
              _repeat,
              customIntervalValue: _customInterval?.value,
              customIntervalUnit: _customInterval?.unit,
            ),
      onTap: _pickRepeat,
    ),
    PillButton(
      label: _tags.isEmpty ? '＋ ${'Tags'.i18n}' : '#${_tags.join(' #')}',
      onTap: _pickTags,
    ),
    if (ServiceConfig.walletsEnabled && _walletCount > 1)
      PillButton(
        label: _wallet?.name ?? 'Choose wallet'.i18n,
        onTap: _pickWallet,
      ),
  ];

  String get _momentLabel {
    final moment = _moment ?? DateTime.now();
    final time = TimeOfDay.fromDateTime(moment).format(context);
    final today = DateUtils.dateOnly(DateTime.now());
    final day = DateUtils.dateOnly(moment);
    if (day == today) return '${'Today'.i18n} $time';
    if (day == DateTime(today.year, today.month, today.day - 1)) {
      return '${'Yesterday'.i18n} $time';
    }
    final locale = resolveDateFormatLocaleTag(
      Localizations.localeOf(context).toString(),
    );
    final format = day.year == today.year
        ? DateFormat.MMMd(locale)
        : DateFormat.yMMMd(locale);
    return '${format.format(day)} $time';
  }

  Future<void> _pickMoment() async {
    final now = DateTime.now();
    final current = _moment ?? now;
    final day = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateTime(1970),
      lastDate: now.add(const Duration(days: 365)),
      builder: (context, child) =>
          DatePickerUtils.buildDatePickerWithFirstDayOfWeek(
            context,
            child,
            getFirstDayOfWeekIndex(),
          ),
    );
    if (day == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(current),
    );
    if (!mounted) return;
    setState(() {
      _moment = DateTime(
        day.year,
        day.month,
        day.day,
        time?.hour ?? current.hour,
        time?.minute ?? current.minute,
      );
    });
  }

  Future<void> _editTitle() async {
    final title = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _TitleSheet(
        initial: _title,
        categoryName: _category?.name,
        database: _database,
      ),
    );
    if (title != null && mounted) setState(() => _title = title);
  }

  Future<void> _editNote() async {
    final note = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _NoteSheet(initial: _note),
    );
    if (note != null && mounted) setState(() => _note = note);
  }

  Future<void> _pickRepeat() async {
    final picked = await showModalBottomSheet<(RecurrentPeriod?,)>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) => ListView(
        shrinkWrap: true,
        children: [
          for (final period in [null, ...RecurrentPeriod.values])
            ListTile(
              title: Text(
                period == null
                    ? 'Not repeat'.i18n
                    : recurrentPeriodString(period),
              ),
              trailing: period == _repeat ? const Icon(Icons.check) : null,
              selected: period == _repeat,
              onTap: () => Navigator.pop(context, (period,)),
            ),
        ],
      ),
    );
    if (picked == null || !mounted) return;
    CustomIntervalSelection? interval;
    if (picked.$1 == RecurrentPeriod.Custom) {
      interval = await showDialog<CustomIntervalSelection>(
        context: context,
        builder: (_) => CustomIntervalDialog(
          initialValue: _customInterval?.value,
          initialUnit: _customInterval?.unit,
        ),
      );
      if (interval == null || !mounted) return;
    }
    setState(() {
      _repeat = picked.$1;
      _customInterval = interval;
    });
  }

  Future<void> _pickTags() async {
    final tags = await Navigator.push<Set<String>>(
      context,
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => TagSelectionDialog(initialSelectedTags: _tags),
      ),
    );
    if (tags != null && mounted) setState(() => _tags = tags);
  }

  Future<void> _pickWallet() async {
    final wallet = await Navigator.push<Wallet>(
      context,
      MaterialPageRoute(builder: (_) => WalletPickerPage()),
    );
    if (wallet != null && mounted) setState(() => _setWallet(wallet));
  }
}

/// Free text of any length, on several lines when needed.
class _NoteSheet extends StatefulWidget {
  const _NoteSheet({required this.initial});

  final String initial;

  @override
  State<_NoteSheet> createState() => _NoteSheetState();
}

class _NoteSheetState extends State<_NoteSheet> {
  late final _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: EdgeInsets.fromLTRB(
      16,
      0,
      16,
      16 + MediaQuery.viewInsetsOf(context).bottom,
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _controller,
          autofocus: true,
          minLines: 2,
          maxLines: 5,
          keyboardType: TextInputType.multiline,
          decoration: InputDecoration(
            labelText: 'Note'.i18n,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
          ),
        ),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: () => Navigator.pop(context, _controller.text.trim()),
          child: Text('OK'.i18n),
        ),
      ],
    ),
  );
}

/// Record name, with earlier names of the same category as suggestions.
class _TitleSheet extends StatefulWidget {
  const _TitleSheet({
    required this.initial,
    required this.categoryName,
    required this.database,
  });

  final String initial;
  final String? categoryName;
  final DatabaseInterface database;

  @override
  State<_TitleSheet> createState() => _TitleSheetState();
}

class _TitleSheetState extends State<_TitleSheet> {
  late final _controller = TextEditingController(text: widget.initial);
  List<String> _suggestions = const [];

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _suggest(String text) async {
    final category = widget.categoryName;
    if (category == null) return;
    final titles = await widget.database.suggestedRecordTitles(text, category);
    if (!mounted || text != _controller.text) return;
    setState(() => _suggestions = titles.take(5).toList());
  }

  void _done(String text) => Navigator.pop(context, text.trim());

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(
      16,
      0,
      16,
      16 + MediaQuery.viewInsetsOf(context).bottom,
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _controller,
          autofocus: true,
          maxLength: 60,
          textInputAction: TextInputAction.done,
          onChanged: _suggest,
          onSubmitted: _done,
          decoration: InputDecoration(
            labelText: 'Record name'.i18n,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
          ),
        ),
        if (_suggestions.isNotEmpty)
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final title in _suggestions)
                PillButton(label: title, onTap: () => _done(title)),
            ],
          ),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: () => _done(_controller.text),
          child: Text('OK'.i18n),
        ),
      ],
    ),
  );
}
