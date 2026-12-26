import 'package:flutter/material.dart';
import 'package:piggybank/categories/categories-tab-page-edit.dart';
import 'package:piggybank/finance/finance-page.dart';
import 'package:piggybank/finance/plan-page.dart';
import 'package:piggybank/finance/stocks-page.dart';
import 'package:piggybank/i18n.dart';
import 'package:piggybank/recurrent_record_patterns/patterns-page-view.dart';
import 'package:piggybank/services/home-widget-service.dart';
import 'package:piggybank/services/service-config.dart';
import 'package:piggybank/settings/backup-page.dart';
import 'package:piggybank/settings/csv_import/csv_import_page.dart';
import 'package:piggybank/settings/customization-page.dart';
import 'package:piggybank/settings/home-widgets-page.dart';
import 'package:piggybank/shell.dart';

/// One feature: what it is called, how to use it and where it lives.
class GuideTopic {
  const GuideTopic({
    required this.sticker,
    required this.title,
    required this.steps,
    required this.open,
  });

  final String sticker;
  final String title;
  final List<String> steps;

  /// Leads to the feature itself.
  final void Function(BuildContext context) open;
}

typedef GuideGroup = ({String title, List<GuideTopic> topics});

void Function(BuildContext) _page(Widget Function() page) =>
    (context) => Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => page()),
    );

void Function(BuildContext) _shell(void Function(ShellState shell) go) => (_) {
  final shell = ShellState.instance;
  if (shell != null) go(shell);
};

/// Every feature in the order a new user meets it. Built on demand, so the
/// texts follow the language.
List<GuideGroup> guideGroups() => [
  (
    title: 'Records'.i18n,
    topics: [
      GuideTopic(
        sticker: 'pencil',
        title: 'Add a new record'.i18n,
        steps: [
          'Tap ＋ at the bottom, enter the amount and pick a category.'.i18n,
          'The keypad can calculate, such as 120 + 45.'.i18n,
          'What you enter often shows up as a shortcut that fills everything in.'
              .i18n,
          'Tap a record to change it. Press and hold to select several.'.i18n,
          'Notes show under each record. Open a record to hide one.'.i18n,
        ],
        open: _shell((shell) => shell.openAdd()),
      ),
      GuideTopic(
        sticker: 'apps',
        title: 'Categories'.i18n,
        steps: [
          'While adding a record, tap New category and type a name. Fitting pictures come first.'
              .i18n,
          'A character or an emoji works as a picture too.'.i18n,
          'Drag to change the order'.i18n,
          'Archive the ones you no longer use. Their records stay.'.i18n,
        ],
        open: _page(() => TabCategories()),
      ),
      GuideTopic(
        sticker: 'renew',
        title: 'Recurrent Records'.i18n,
        steps: [
          'For rent or subscriptions, set Repeat while adding the record.'.i18n,
          'From then on it is entered for you every time.'.i18n,
          'To stop it, delete it from the recurrent records in the settings.'
              .i18n,
        ],
        open: _page(() => PatternsPageView()),
      ),
      GuideTopic(
        sticker: 'clock',
        title: 'Choose a month'.i18n,
        steps: [
          'Tap the month at the top to pick another month, a whole year or your own dates.'
              .i18n,
          'Swipe sideways on the home page or the calendar to change the month.'
              .i18n,
          'The magnifier finds records and can filter them by category or tag.'
              .i18n,
        ],
        open: _shell((shell) => shell.showHome()),
      ),
      GuideTopic(
        sticker: 'sun',
        title: 'Calendar'.i18n,
        steps: [
          'Every day shows what you spent. Tap one to see its records.'.i18n,
          'With a day selected, ＋ adds the record to that day.'.i18n,
        ],
        open: _shell((shell) => shell.showCalendar()),
      ),
      GuideTopic(
        sticker: 'chart',
        title: 'Insights'.i18n,
        steps: [
          'See where the money goes in a month, six months, a year or your own dates.'
              .i18n,
          'Tap a category to see its records.'.i18n,
          'Further down is your salary growth, and where the money you kept went.'
              .i18n,
          'The button at the top exports a CSV or PDF file.'.i18n,
        ],
        open: _shell((shell) => shell.showInsights()),
      ),
    ],
  ),
  (
    title: 'Finance'.i18n,
    topics: [
      if (ServiceConfig.budgetsEnabled)
        GuideTopic(
          sticker: 'jar',
          title: 'Monthly budget'.i18n,
          steps: [
            'The card on the home page shows what you can still spend this month, and per day.'
                .i18n,
            'Tap the card, then drag or type the amount.'.i18n,
            'Only the monthly budget is used up by everyday spending. Funds and savings are separate.'
                .i18n,
          ],
          open: _shell((shell) => shell.showHome()),
        ),
      GuideTopic(
        sticker: 'bank',
        title: 'Deposits'.i18n,
        steps: [
          'Add up your bank accounts and cash. Your entries keep it up to date from now on.'
              .i18n,
          'Money without a purpose is general savings. Use it whenever you like.'
              .i18n,
          'Compare with your bank now and then. A difference goes to general savings.'
              .i18n,
        ],
        open: _shell((shell) => shell.showFinance(FinanceSection.savings)),
      ),
      GuideTopic(
        sticker: 'salary',
        title: 'Monthly plan'.i18n,
        steps: [
          'Decide how much of each salary goes to the budget, savings and funds.'
              .i18n,
          'When your salary is entered, the funds and the emergency fund get their share. The rest stays in savings.'
              .i18n,
          'Whatever is left of the budget at the end of the month becomes savings.'
              .i18n,
        ],
        open: _page(() => const PlanPage()),
      ),
      GuideTopic(
        sticker: 'travel',
        title: 'Funds'.i18n,
        steps: [
          'For things that do not happen every month, such as travel. What you save up does not strain the budget later.'
              .i18n,
          'Link categories to a fund, and it pays for them by itself.'.i18n,
          'What is left can add up month by month or return to savings.'.i18n,
        ],
        open: _shell((shell) => shell.showFinance(FinanceSection.savings)),
      ),
      GuideTopic(
        sticker: 'umbrella',
        title: 'Emergency fund'.i18n,
        steps: [
          'Money for bad times. Choose how many months it should last.'.i18n,
          'The months follow from your everyday spending. What funds pay is not included.'
              .i18n,
        ],
        open: _shell((shell) => shell.showFinance(FinanceSection.savings)),
      ),
      GuideTopic(
        sticker: 'star',
        title: 'Wish list'.i18n,
        steps: [
          'Add what you would like to buy and see when you can afford it.'.i18n,
          'Choose who pays: general savings or a fund.'.i18n,
          'Drag to change the order'.i18n,
          'Wishes at the top are paid for first.'.i18n,
        ],
        open: _shell((shell) => shell.showFinance(FinanceSection.goals)),
      ),
      GuideTopic(
        sticker: 'flag',
        title: 'Milestones'.i18n,
        steps: [
          'Aim for total assets, months of emergency fund or dividends, or make up your own goal.'
              .i18n,
          'Set one and the app tells you when you get there.'.i18n,
          'Once reached it stays, even if the amount drops later.'.i18n,
        ],
        open: _shell((shell) => shell.showFinance(FinanceSection.goals)),
      ),
      GuideTopic(
        sticker: 'invest',
        title: 'Stocks and ETFs'.i18n,
        steps: [
          'Enter the symbol, the shares and the price. Use Already owned for what you bought earlier.'
              .i18n,
          'Tap Update prices to get the closing prices. Only then does the app go online.'
              .i18n,
          'Enter dividends as income in a category such as Dividends, and they are counted here.'
              .i18n,
        ],
        open: _page(() => const StocksPage()),
      ),
    ],
  ),
  (
    title: 'Settings'.i18n,
    topics: [
      GuideTopic(
        sticker: 'shield',
        title: 'Backup'.i18n,
        steps: [
          'Turn on the automatic backup and choose every day, week or month.'
              .i18n,
          'Pick your own folder, so the files stay when the app is removed.'
              .i18n,
          'Restoring shows what will change before anything is written.'.i18n,
        ],
        open: _page(() => BackupPage()),
      ),
      GuideTopic(
        sticker: 'receipt',
        title: 'Import from CSV'.i18n,
        steps: [
          'Choose a CSV file from your bank or another app.'.i18n,
          'Match its columns to amount, category and date, and check the preview.'
              .i18n,
        ],
        open: _page(() => const CsvImportPage()),
      ),
      GuideTopic(
        sticker: 'key',
        title: 'Privacy'.i18n,
        steps: [
          'The eye at the top hides amounts and notes.'.i18n,
          'Under Customization you can lock the app with your PIN or fingerprint.'
              .i18n,
          'Your records are stored on this device only.'.i18n,
        ],
        open: _page(() => CustomizationPage()),
      ),
      GuideTopic(
        sticker: 'palette',
        title: 'Appearance'.i18n,
        steps: [
          'Switch between light and dark right in the settings.'.i18n,
          'Under Customization you can change the language, the colors and the home page.'
              .i18n,
        ],
        open: _page(() => CustomizationPage()),
      ),
      if (HomeWidgetService.isSupported)
        GuideTopic(
          sticker: 'phone',
          title: 'Home screen widgets'.i18n,
          steps: [
            'Widgets show your budget or totals on the home screen of your phone.'
                .i18n,
          ],
          open: _page(() => const HomeWidgetsPage()),
        ),
    ],
  ),
];
