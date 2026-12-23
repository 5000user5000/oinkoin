import 'package:flutter/material.dart';
import 'package:piggybank/components/astra-controls.dart';
import 'package:piggybank/components/category_icon_circle.dart';
import 'package:piggybank/guide/guide-topics.dart';
import 'package:piggybank/i18n.dart';
import 'package:piggybank/services/sticker-catalog.dart';
import 'package:piggybank/shell.dart';
import 'package:piggybank/theme/astra-colors.dart';

/// Every feature by topic, plus the short tour of the main pages.
class GuidePage extends StatelessWidget {
  const GuidePage({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = AstraColors.of(context);
    final groups = guideGroups();
    final topics = [for (final group in groups) ...group.topics];
    return Scaffold(
      appBar: AppBar(title: Text('Tutorial'.i18n)),
      body: ListView(
        padding: const EdgeInsets.only(top: 8, bottom: 16),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
            child: Material(
              color: colors.hero,
              borderRadius: BorderRadius.circular(22),
              clipBehavior: Clip.antiAlias,
              child: ListTile(
                contentPadding: const EdgeInsets.fromLTRB(18, 10, 14, 10),
                textColor: colors.onHero,
                iconColor: colors.onHero,
                title: Text(
                  'Take the tour'.i18n,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                subtitle: Text(
                  'See where everything is, in less than a minute.'.i18n,
                ),
                trailing: const Icon(Icons.play_circle_outline, size: 32),
                onTap: () => ShellState.instance?.startTour(),
              ),
            ),
          ),
          for (final group in groups)
            SettingsGroup(
              title: group.title,
              children: [
                for (final topic in group.topics)
                  ListTile(
                    contentPadding: const EdgeInsets.fromLTRB(14, 2, 12, 2),
                    leading: StickerImage(
                      asset: StickerCatalog.assetFor(topic.sticker),
                      size: 38,
                    ),
                    title: Text(topic.title),
                    trailing: Icon(
                      Icons.chevron_right,
                      size: 20,
                      color: colors.muted,
                    ),
                    onTap: () => Navigator.push<void>(
                      context,
                      MaterialPageRoute(
                        builder: (_) => GuideTopicPage(
                          topics: topics,
                          start: topics.indexOf(topic),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

/// The steps of one feature. Next leads through all of them without going
/// back to the list.
class GuideTopicPage extends StatefulWidget {
  const GuideTopicPage({super.key, required this.topics, required this.start});

  final List<GuideTopic> topics;
  final int start;

  @override
  State<GuideTopicPage> createState() => _GuideTopicPageState();
}

class _GuideTopicPageState extends State<GuideTopicPage> {
  late int _index = widget.start;

  @override
  Widget build(BuildContext context) {
    final colors = AstraColors.of(context);
    final topic = widget.topics[_index];
    final last = _index == widget.topics.length - 1;
    return Scaffold(
      appBar: AppBar(
        title: Text('Tutorial'.i18n),
        actions: [
          Center(
            child: Text(
              '${_index + 1} / ${widget.topics.length}',
              style: TextStyle(fontSize: 14, color: colors.muted),
            ),
          ),
          const SizedBox(width: 18),
        ],
      ),
      body: ListView(
        // A new list per topic starts at the top.
        key: ValueKey(_index),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        children: [
          Center(
            child: StickerImage(
              asset: StickerCatalog.assetFor(topic.sticker),
              size: 96,
            ),
          ),
          const SizedBox(height: 14),
          Semantics(
            header: true,
            child: Text(
              topic.title,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
            ),
          ),
          const SizedBox(height: 18),
          AstraCard(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
            child: Column(
              children: [
                for (final (i, step) in topic.steps.indexed)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          constraints: const BoxConstraints(
                            minWidth: 28,
                            minHeight: 28,
                          ),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: colors.accentSoft,
                            shape: BoxShape.circle,
                          ),
                          child: Text(
                            '${i + 1}',
                            style: TextStyle(
                              color: colors.ink,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.only(top: 3),
                            child: Text(
                              step,
                              style: const TextStyle(
                                fontSize: 16,
                                height: 1.45,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: BottomActions(
        children: [
          OutlinedButton(
            onPressed: last
                ? () => Navigator.pop(context)
                : () => setState(() => _index++),
            child: Text(last ? 'Done'.i18n : 'Next'.i18n),
          ),
          FilledButton(
            onPressed: () => topic.open(context),
            child: Text('Try it'.i18n),
          ),
        ],
      ),
    );
  }
}
