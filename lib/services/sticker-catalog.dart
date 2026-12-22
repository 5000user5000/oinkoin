import 'package:flutter/widgets.dart';
import 'package:piggybank/i18n.dart';
import 'package:piggybank/models/category-type.dart';
import 'package:piggybank/services/csv-category-style.dart';
import 'package:piggybank/models/category.dart';

/// The built-in category pictures.
///
/// A category stores its choice in the existing `icon_emoji` text column, so
/// neither the database schema nor the backup format changes:
///
/// * `sticker:<id>` shows `assets/images/journal_<id>.png`;
/// * `badge:<color>:<text>` shows one character or emoji on a colored tile;
/// * anything else is still a plain emoji, as before.
class StickerCatalog {
  static const _stickerPrefix = 'sticker:';
  static const _badgePrefix = 'badge:';

  /// Tile colors of text badges (ARGB), the same pastels as the stickers.
  static const badgeColors = [
    0xFFFFA3AD,
    0xFFFFA45C,
    0xFFFFD06B,
    0xFF8FCB9B,
    0xFF8ECDEE,
    0xFFC3AEEB,
  ];

  /// Groups shown in the picker, named by [groupLabels].
  static const groups = <(String, List<String>)>[
    (
      'Food and drink',
      [
        'bento', 'ramen', 'hotpot', 'sushi', 'burger', 'pizza', 'toast',
        'egg', 'fish', 'apple', 'groceries', 'plate', 'coffee', 'tea', 'beer',
        'wine', 'water', 'cake', 'donut', 'icecream', 'candy',
      ],
    ),
    (
      'Wear',
      [
        'tshirt', 'dress', 'pants', 'coat', 'cap', 'bag', 'boot', 'sock',
        'glasses', 'watch', 'ring', 'hanger', 'beauty', 'lotion', 'nail',
        'scissors',
      ],
    ),
    (
      'Digital',
      [
        'ai', 'aichat', 'chip', 'digital', 'phone', 'apps', 'renew', 'cloud',
        'wifi', 'video', 'tv', 'headphones', 'note', 'camera', 'battery',
      ],
    ),
    (
      'Home life',
      [
        'rent', 'utilities', 'bolt', 'drop', 'fire', 'shopping', 'tissue',
        'spray', 'wash', 'fridge', 'bed', 'sofa', 'lamp', 'hammer', 'key',
        'plant', 'parcel',
      ],
    ),
    (
      'Transport',
      [
        'car', 'scooter', 'train', 'bus', 'taxi', 'bike', 'gas', 'parking',
        'plane', 'ship', 'travel', 'pin',
      ],
    ),
    (
      'Health',
      [
        'medical', 'pill', 'tooth', 'heartbeat', 'steth', 'dumbbell',
        'sports', 'ball', 'spa',
      ],
    ),
    (
      'Family',
      [
        'family', 'baby', 'cat', 'dog', 'gift', 'redenv', 'donation', 'party',
        'flower', 'balloon', 'lantern', 'tree',
      ],
    ),
    (
      'Leisure',
      [
        'leisure', 'ticket', 'popcorn', 'mic', 'book', 'guitar', 'palette',
        'tent', 'dice', 'puzzle',
      ],
    ),
    (
      'Work and study',
      [
        'education', 'pencil', 'gradcap', 'office', 'briefcase', 'mail',
        'globe',
      ],
    ),
    (
      'Money',
      [
        'salary', 'bonus', 'dividend', 'income', 'invest', 'chart', 'coins',
        'cash', 'wallet', 'jar', 'bank', 'card', 'receipt', 'tax', 'shield',
        'umbrella', 'refund', 'swapcoin', 'resale', 'clover',
      ],
    ),
    (
      'General',
      [
        'misc', 'star', 'heart', 'flag', 'bookmark', 'bell', 'clock', 'smile',
        'sun', 'moon', 'rainbow', 'leaf', 'crown', 'ribbon', 'question',
      ],
    ),
  ];

  /// Translated names of [groups], in the same order.
  static List<String> get groupLabels => [
    'Food and drink'.i18n,
    'Wear'.i18n,
    'Digital'.i18n,
    'Home life'.i18n,
    'Transport'.i18n,
    'Health'.i18n,
    'Family'.i18n,
    'Leisure'.i18n,
    'Work and study'.i18n,
    'Money'.i18n,
    'General'.i18n,
  ];

  /// Traditional Chinese names for screen readers. Other languages read the
  /// English id: 154 picture names are not worth translating 27 times.
  static const _names = {
    'bento': '便當',
    'ramen': '麵',
    'hotpot': '火鍋',
    'sushi': '壽司',
    'burger': '漢堡',
    'pizza': '披薩',
    'toast': '吐司',
    'egg': '荷包蛋',
    'fish': '魚',
    'apple': '水果',
    'groceries': '菜籃',
    'plate': '餐具',
    'coffee': '咖啡',
    'tea': '珍奶',
    'beer': '啤酒',
    'wine': '紅酒',
    'water': '瓶裝水',
    'cake': '蛋糕',
    'donut': '甜甜圈',
    'icecream': '冰淇淋',
    'candy': '糖果',
    'tshirt': '上衣',
    'dress': '洋裝',
    'pants': '褲子',
    'coat': '外套',
    'cap': '帽子',
    'bag': '包包',
    'boot': '靴子',
    'sock': '襪子',
    'glasses': '眼鏡',
    'watch': '手錶',
    'ring': '戒指',
    'hanger': '衣架',
    'beauty': '口紅',
    'lotion': '乳液',
    'nail': '指甲油',
    'scissors': '剪刀',
    'ai': '機器人',
    'aichat': 'AI對話',
    'chip': '晶片',
    'digital': '筆電',
    'phone': '手機',
    'apps': '應用程式',
    'renew': '訂閱續約',
    'cloud': '雲端',
    'wifi': '網路',
    'video': '影片',
    'tv': '電視',
    'headphones': '耳機',
    'note': '音符',
    'camera': '相機',
    'battery': '電池',
    'rent': '房子',
    'utilities': '燈泡與水滴',
    'bolt': '閃電',
    'drop': '水滴',
    'fire': '火焰',
    'shopping': '購物袋',
    'tissue': '衛生紙',
    'spray': '清潔劑',
    'wash': '洗衣機',
    'fridge': '冰箱',
    'bed': '床',
    'sofa': '沙發',
    'lamp': '檯燈',
    'hammer': '鐵鎚',
    'key': '鑰匙',
    'plant': '盆栽',
    'parcel': '包裹',
    'car': '汽車',
    'scooter': '機車',
    'train': '捷運',
    'bus': '公車',
    'taxi': '計程車',
    'bike': '腳踏車',
    'gas': '加油',
    'parking': '停車',
    'plane': '飛機',
    'ship': '船',
    'travel': '行李箱',
    'pin': '地點',
    'medical': 'OK繃',
    'pill': '藥丸',
    'tooth': '牙齒',
    'heartbeat': '心跳',
    'steth': '聽診器',
    'dumbbell': '啞鈴',
    'sports': '球鞋',
    'ball': '籃球',
    'spa': '蓮花',
    'family': '家人',
    'baby': '奶瓶',
    'cat': '貓',
    'dog': '狗',
    'gift': '禮物',
    'redenv': '紅包',
    'donation': '捧著愛心',
    'party': '拉炮',
    'flower': '花',
    'balloon': '氣球',
    'lantern': '燈籠',
    'tree': '聖誕樹',
    'leisure': '遊戲手把',
    'ticket': '票券',
    'popcorn': '爆米花',
    'mic': '麥克風',
    'book': '書',
    'guitar': '吉他',
    'palette': '調色盤',
    'tent': '帳篷',
    'dice': '骰子',
    'puzzle': '拼圖',
    'education': '書本與鉛筆',
    'pencil': '鉛筆',
    'gradcap': '學士帽',
    'office': '記事板',
    'briefcase': '公事包',
    'mail': '信封',
    'globe': '地球儀',
    'salary': '薪水袋',
    'bonus': '獎盃',
    'dividend': '小豬撲滿',
    'income': '零錢包',
    'invest': '長出錢的芽',
    'chart': '走勢圖',
    'coins': '硬幣',
    'cash': '鈔票',
    'wallet': '錢包',
    'jar': '存錢罐',
    'bank': '銀行',
    'card': '信用卡',
    'receipt': '收據',
    'tax': '稅單',
    'shield': '盾牌',
    'umbrella': '雨傘',
    'refund': '退回箭頭',
    'swapcoin': '換匯',
    'resale': '標籤',
    'clover': '幸運草',
    'misc': '收納盒',
    'star': '星星',
    'heart': '愛心',
    'flag': '旗子',
    'bookmark': '書籤',
    'bell': '鈴鐺',
    'clock': '時鐘',
    'smile': '笑臉',
    'sun': '太陽',
    'moon': '月亮',
    'rainbow': '彩虹',
    'leaf': '葉子',
    'crown': '皇冠',
    'ribbon': '獎章',
    'question': '問號',
  };

  /// `words>stickers`, most specific first. Latin words match whole words only.
  static const _rules = [
    'ai|gpt|chatgpt|claude|gemini|copilot|openai|人工智慧|機器人>ai aichat chip',
    '信用卡|卡費|刷卡>card receipt',
    '帽>cap',
    '褲|牛仔>pants',
    '裙|洋裝>dress',
    '外套|大衣|羽絨>coat tshirt',
    '襪>sock',
    '球鞋|運動鞋|跑鞋>sports boot',
    '鞋|靴>boot sports',
    '包包|皮包|背包|皮夾>bag travel wallet',
    '洗衣|送洗|乾洗>wash hanger',
    '衣|服飾|t恤|襯衫|治裝|uniqlo|穿搭>tshirt hanger dress coat pants bag',
    '眼鏡|隱形>glasses',
    '手錶|腕錶>watch',
    '飾品|戒指|項鍊|首飾|珠寶|結婚|婚禮>ring heart',
    '保養|乳液|面膜|香水>lotion beauty',
    '化妝|口紅|彩妝|美妝>beauty lotion nail',
    '指甲|美甲>nail',
    '理髮|剪髮|美髮|頭髮|染髮|髮廊>scissors',
    '行動電源|充電|電池>battery bolt',
    '雲端|icloud|備份|dropbox>cloud digital',
    'netflix|youtube|disney|影音|串流|追劇>video tv popcorn',
    '音樂|spotify|kkbox>headphones note',
    '耳機|音響>headphones',
    '訂閱|會員|月費|年費|續約>renew apps video',
    '網路|wifi|寬頻|光纖>wifi phone',
    '電話|手機|電信|門號>phone wifi',
    'app|軟體|程式>apps digital',
    '相機|攝影|拍照|照片>camera',
    '電視>tv video',
    '電腦|筆電|3c|數位|電子|螢幕|鍵盤|平板>digital chip phone battery',
    '家電|冰箱|冷氣>fridge wash',
    '沙發|家具|傢俱>sofa bed lamp',
    '床|寢具|棉被|枕>bed',
    '燈籠|元宵|中秋|拜拜|廟|祭拜>lantern',
    '燈>lamp',
    '維修|修理|工具|五金|裝潢|修繕|水電工>hammer',
    '清潔|打掃|洗劑>spray tissue',
    '衛生紙|日用|生活用品|耗材>tissue shopping spray',
    '瓦斯>fire',
    '電費>bolt utilities',
    '水費>drop utilities',
    '水電>utilities bolt drop fire',
    '管理費|鑰匙|押金>key rent',
    '網購|包裹|宅配|運費|快遞|蝦皮|寄件>parcel shopping',
    '早餐|早午餐|吐司|麵包>toast egg',
    '咖啡>coffee',
    '甜甜圈>donut',
    '甜點|蛋糕|下午茶>cake donut icecream',
    '冰>icecream',
    '零食|糖果|餅乾>candy donut',
    '火鍋>hotpot',
    '壽司|日料|日式>sushi fish',
    '漢堡|速食|炸雞>burger',
    '披薩|pizza>pizza',
    '麵|宵夜>ramen egg',
    '水果|蘋果>apple',
    '海鮮|魚>fish',
    '紅酒>wine',
    '酒|啤酒>beer wine',
    '飲用水|礦泉水>water',
    '茶|飲料|飲品|手搖|珍奶>tea coffee water',
    '菜|超市|食材|全聯|市場>groceries apple egg fish',
    '聚餐|餐廳|晚餐|大餐|外食>plate bento hotpot',
    '午餐|便當|餐|吃|食>bento plate ramen',
    '飛機|機票|出國|日本>plane travel globe',
    '船|郵輪>ship',
    '旅|住宿|飯店|民宿>travel plane pin tent',
    '捷運|火車|高鐵|地鐵|悠遊卡>train',
    '公車|客運>bus',
    '計程車|uber|taxi>taxi',
    '腳踏車|單車|自行車|youbike>bike',
    '加油|油錢|油資>gas car',
    '停車|過路費|etc>parking car',
    '機車>scooter gas',
    '車|交通|通勤>car train bus scooter',
    '牙>tooth',
    '健檢|體檢|心臟>heartbeat steth',
    '看診|掛號|醫|診所>medical steth pill',
    '藥|保健|維他命>pill medical',
    '健身|重訓|gym>dumbbell sports',
    '球>ball',
    '運動|跑步|瑜珈|游泳>sports dumbbell ball',
    '按摩|spa|放鬆>spa',
    '紅包>redenv gift',
    '爸|媽|父母|孝親|家人|家用|長輩|老婆|老公>family redenv heart',
    '小孩|寶寶|孩子|育兒|奶粉|尿布>baby family',
    '貓|喵>cat',
    '狗|汪>dog',
    '寵物|毛小孩|飼料>cat dog',
    '禮物|送禮|禮品|生日>gift cake balloon flower',
    '捐|公益|香油>donation heart',
    '聖誕>tree gift',
    '派對|聚會|慶生|尾牙|聯誼>party balloon plate',
    '花束|鮮花|花店>flower',
    '園藝|植物|盆栽>plant leaf flower',
    '電影>popcorn ticket',
    '唱歌|ktv>mic',
    '展覽|演唱會|票>ticket',
    '樂器|吉他|鋼琴>guitar note',
    '畫|手作|美術|文創>palette',
    '露營|登山|戶外>tent',
    '桌遊>dice',
    '模型|玩具|公仔|拼圖>puzzle dice',
    '玩|遊戲|娛樂|休閒|steam|switch>leisure dice ticket',
    '語言|英文|日文|國外|海外>globe education',
    '文具|筆>pencil',
    '學費|補習|課|進修|學>gradcap education pencil',
    '書|閱讀|雜誌>book education',
    '工作|出差|公務|辦公>briefcase office',
    '郵|寄信>mail',
    '房貸|車貸|學貸|貸款|銀行>bank',
    '薪>salary cash',
    '獎金|年終|紅利>bonus coins',
    '利息|配息|股息>dividend coins',
    '股|投資|基金|etf|定期定額>chart invest coins',
    '保險|保費>shield umbrella',
    '稅>tax receipt',
    '帳單|手續費|罰>receipt',
    '儲蓄|存錢>jar dividend',
    '現金|零用>cash wallet',
    '換匯|外幣>swapcoin globe',
    '退>refund',
    '樂透|彩券|中獎|發票>clover receipt',
    '二手|賣>resale',
    '環保>leaf',
    '房|租|家>rent key sofa',
    '購物|買|逛街>shopping bag parcel',
    '其他|雜>misc star',
  ];

  static final List<(List<Pattern>, List<String>)> _matchers = [
    for (final rule in _rules)
      if (rule.split('>') case [final words, final ids])
        (
          [
            for (final word in words.split('|'))
              RegExp(r'^[a-z0-9]+$').hasMatch(word)
                  ? RegExp('(^|[^a-z])$word([^a-z]|\$)')
                  : word,
          ],
          ids.split(' '),
        ),
  ];

  static final Set<String> ids = {
    for (final (_, stickers) in groups) ...stickers,
  };

  static String assetFor(String id) => 'assets/images/journal_$id.png';

  static String nameFor(String id, {required bool chinese}) =>
      chinese ? _names[id] ?? id : id;

  static String stickerValue(String id) => '$_stickerPrefix$id';

  static String badgeValue(int color, String text) =>
      '$_badgePrefix$color:$text';

  /// The sticker id stored in [value], or null. Unknown ids (from a newer
  /// version's backup) fall back to the generic box instead of raw text.
  static String? parseSticker(String? value) {
    if (value == null || !value.startsWith(_stickerPrefix)) return null;
    final id = value.substring(_stickerPrefix.length);
    return ids.contains(id) ? id : 'misc';
  }

  static ({int color, String text})? parseBadge(String? value) {
    if (value == null || !value.startsWith(_badgePrefix)) return null;
    final rest = value.substring(_badgePrefix.length);
    final split = rest.indexOf(':');
    if (split < 0) return null;
    final color = int.tryParse(rest.substring(0, split)) ?? 0;
    return (
      color: badgeColors[color.clamp(0, badgeColors.length - 1)],
      text: badgeText(rest.substring(split + 1)),
    );
  }

  /// Stickers that fit a category [name], best first. Empty when none does.
  static List<String> suggestionsFor(String name) {
    final query = name.trim().toLowerCase();
    if (query.isEmpty) return const [];
    return {
      for (final (words, stickers) in _matchers)
        if (words.any(query.contains)) ...stickers,
    }.toList();
  }

  /// The short text of a badge: up to two Latin letters or digits, otherwise
  /// the first character or emoji.
  static String badgeText(String name) {
    final text = name.trim();
    if (text.isEmpty) return '';
    final latin = RegExp(r'^[A-Za-z0-9]{1,2}').firstMatch(text);
    return latin != null ? latin[0]!.toUpperCase() : text.characters.first;
  }

  /// The picture a new category called [name] starts with.
  static String defaultFor(String name) {
    final suggestions = suggestionsFor(name);
    if (suggestions.isNotEmpty) return stickerValue(suggestions.first);
    return badgeText(name).isEmpty
        ? stickerValue('misc')
        : badgeValue(4, badgeText(name));
  }

  /// The sticker [category] is showing now, including the ones that come from
  /// the CSV import styles. Null when it uses an older icon, emoji or badge.
  static String? shownBy(Category category) {
    final own = parseSticker(category.iconEmoji);
    if (own != null) return own;
    return RegExp(r'journal_(\w+)\.png$')
        .firstMatch(
          CsvCategoryStyle.stickerFor(
                category.name,
                category.icon,
                category.color,
                category.iconEmoji,
              ) ??
              '',
        )
        ?.group(1);
  }

  /// Suggested names for an empty ledger. The user picks the ones they want;
  /// nothing is added on its own.
  static List<(String, String)> startersFor(CategoryType type) =>
      type == CategoryType.expense
      ? [
          ('Eating out'.i18n, 'bento'),
          ('Drinks'.i18n, 'tea'),
          ('Groceries'.i18n, 'groceries'),
          ('Transport'.i18n, 'car'),
          ('Shopping'.i18n, 'shopping'),
          ('Rent'.i18n, 'rent'),
          ('Utilities'.i18n, 'utilities'),
          ('Leisure'.i18n, 'leisure'),
        ]
      : [
          ('Salary'.i18n, 'salary'),
          ('Bonus'.i18n, 'bonus'),
          ('Dividends'.i18n, 'dividend'),
          ('Other income'.i18n, 'income'),
        ];
}
