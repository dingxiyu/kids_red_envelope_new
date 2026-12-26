/// 整数精度与多孩账本强类型模型（V2.5：净资产/负债、买入理由、陪伴天数、分红生活锚定、汇率）
class MoneyMath {
  const MoneyMath._();

  static const int qtyScale = 1000000; // 10^6
  static const int priceScale = 10000; // 10^4
  static const int fxScale = 1000000; // 10^6

  static int? parseMajorToMinor(String raw) {
    final trimmed = raw.trim().replaceAll(',', '').replaceAll('¥', '');
    if (trimmed.isEmpty) return null;
    final negative = trimmed.startsWith('-');
    final unsigned = negative ? trimmed.substring(1) : trimmed;
    final match = RegExp(r'^(\d+)(?:\.(\d{0,2}))?$').firstMatch(unsigned);
    if (match == null) return null;
    final major = int.parse(match.group(1)!);
    final fracStr = (match.group(2) ?? '').padRight(2, '0');
    final minor = major * 100 + int.parse(fracStr);
    return negative ? -minor : minor;
  }

  static int? parsePriceScaled(String raw) {
    final trimmed = raw.trim().replaceAll(',', '').replaceAll('¥', '');
    final v = double.tryParse(trimmed);
    if (v == null || v < 0) return null;
    return (v * priceScale).round();
  }

  static int? parseQtyScaled(String raw) {
    final trimmed = raw.trim().replaceAll(',', '');
    final v = double.tryParse(trimmed);
    if (v == null || v <= 0) return null;
    return (v * qtyScale).round();
  }

  static int? parseFxRateScaled(String raw) {
    final trimmed = raw.trim().replaceAll(',', '');
    final v = double.tryParse(trimmed);
    if (v == null || v <= 0) return null;
    return (v * fxScale).round();
  }

  static int? parseYieldBps(String raw) {
    final trimmed = raw.trim().replaceAll('%', '').replaceAll('％', '');
    if (trimmed.isEmpty) return 0;
    final v = double.tryParse(trimmed);
    if (v == null || v < 0) return null;
    return (v * 100).round();
  }

  static String formatYieldBps(int bps) => '${(bps / 100.0).toStringAsFixed(2)}%';

  static int projectedDividendMinor({required int marketValueMinor, required int yieldBps}) {
    if (marketValueMinor <= 0 || yieldBps <= 0) return 0;
    return (marketValueMinor * yieldBps + 5000) ~/ 10000;
  }

  static int convertMinorWithFx({required int minor, required int rateScaled}) {
    if (rateScaled == fxScale) return minor;
    return (minor * rateScaled / fxScale).round();
  }

  static int tradePrincipalMinor({required int qtyScaled, required int priceScaled}) {
    final raw = qtyScaled.abs() * priceScaled;
    return (raw + 50000000) ~/ 100000000;
  }

  static String formatMinor(int minor, {String symbol = '¥', bool signed = false}) {
    final isNeg = minor < 0;
    final absVal = minor.abs();
    final major = absVal ~/ 100;
    final frac = (absVal % 100).toString().padLeft(2, '0');
    final prefix = isNeg ? '-' : (signed && minor > 0 ? '+' : '');
    return '$prefix$symbol${_groupThousands(major)}.$frac';
  }

  static String formatShares(int qtyScaled) {
    final shares = qtyScaled / qtyScale;
    return shares == shares.truncateToDouble()
        ? shares.toInt().toString()
        : shares.toStringAsFixed(2);
  }

  static String formatPrice(int priceScaled) => (priceScaled / priceScale).toStringAsFixed(2);

  static String formatFxRate(int rateScaled) => (rateScaled / fxScale).toStringAsFixed(4);

  /// 分红生活锚定换算（让孩子直观感知“睡后收入”）
  static String dividendLifeAnchor(int dividendMinorCny) {
    if (dividendMinorCny <= 0) return '慢慢长大中，等待第一次结果';
    final books = dividendMinorCny ~/ 5000; // 每 50 元 ≈ 1 本绘本
    if (books >= 1) return '够买 $books 本绘本';
    final iceCreams = dividendMinorCny ~/ 1000; // 每 10 元 ≈ 1 个冰淇淋
    if (iceCreams >= 1) return '够买 $iceCreams 个冰淇淋';
    return '攒下了一颗甜果子';
  }

  static String _groupThousands(int value) {
    final s = value.toString();
    final buf = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) buf.write(',');
      buf.write(s[i]);
    }
    return buf.toString();
  }
}

class ChildProfile {
  const ChildProfile({
    required this.id,
    required this.name,
    required this.avatarKey,
    required this.themeColor,
    required this.birthDate,
    required this.handoverDate,
    required this.defaultCurrency,
  });

  final int id;
  final String name;
  final String avatarKey;
  final String themeColor;
  final String? birthDate;
  final String? handoverDate;
  final String defaultCurrency;

  String get avatarEmoji {
    switch (avatarKey) {
      case 'bunny':
        return '🐰';
      case 'cat':
        return '🐱';
      case 'fox':
        return '🦊';
      case 'panda':
        return '🐼';
      case 'star':
        return '🌟';
      default:
        return '🐻';
    }
  }

  int? daysUntilHandover([DateTime? now]) {
    if (handoverDate == null || handoverDate!.isEmpty) return null;
    final target = DateTime.tryParse(handoverDate!);
    if (target == null) return null;
    final today = now ?? DateTime.now();
    final diff = target.difference(DateTime(today.year, today.month, today.day)).inDays;
    return diff < 0 ? 0 : diff;
  }

  factory ChildProfile.fromMap(Map<String, Object?> map) => ChildProfile(
        id: map['id'] as int,
        name: map['name'] as String,
        avatarKey: (map['avatar_key'] as String?) ?? 'bear',
        themeColor: (map['theme_color'] as String?) ?? '#FF8A4C',
        birthDate: map['birth_date'] as String?,
        handoverDate: map['handover_date'] as String?,
        defaultCurrency: map['default_currency'] as String,
      );
}

class AccountInfo {
  const AccountInfo({
    required this.id,
    required this.childId,
    required this.name,
    required this.accountType,
    required this.currency,
  });

  final int id;
  final int childId;
  final String name;
  final String accountType;
  final String currency;

  factory AccountInfo.fromMap(Map<String, Object?> map) => AccountInfo(
        id: map['id'] as int,
        childId: map['child_id'] as int,
        name: map['name'] as String,
        accountType: map['account_type'] as String,
        currency: map['currency'] as String,
      );
}

class AssetInfo {
  const AssetInfo({
    required this.id,
    required this.symbol,
    required this.name,
    required this.assetType,
    required this.market,
    required this.currency,
    this.thesisNote,
    this.dividendYieldBps = 0,
  });

  final int id;
  final String symbol;
  final String name;
  final String assetType;
  final String market;
  final String currency;
  final String? thesisNote;
  final int dividendYieldBps;

  String get displayLabel => '$symbol · $name';

  factory AssetInfo.fromMap(Map<String, Object?> map) => AssetInfo(
        id: map['id'] as int,
        symbol: map['symbol'] as String,
        name: map['name'] as String,
        assetType: map['asset_type'] as String,
        market: (map['market'] as String?) ?? 'CN_A',
        currency: map['currency'] as String,
        thesisNote: map['thesis_note'] as String?,
        dividendYieldBps: (map['dividend_yield_bps'] as num?)?.toInt() ?? 0,
      );
}


/// 已保存的股票/ETF 模板（供新增标的时快捷回填与自动补全）
class SavedStockTemplate {
  const SavedStockTemplate({
    required this.id,
    required this.symbol,
    required this.name,
    required this.assetType,
    required this.market,
    required this.currency,
    this.thesisNote,
    this.latestPriceScaled,
    this.dividendYieldBps = 0,
  });

  final int id;
  final String symbol;
  final String name;
  final String assetType;
  final String market;
  final String currency;
  final String? thesisNote;
  final int? latestPriceScaled;
  final int dividendYieldBps;

  String get displayLabel => '$symbol · $name';

  factory SavedStockTemplate.fromMap(Map<String, Object?> map) => SavedStockTemplate(
        id: map['id'] as int,
        symbol: map['symbol'] as String,
        name: map['name'] as String,
        assetType: map['asset_type'] as String,
        market: (map['market'] as String?) ?? 'CN_A',
        currency: (map['currency'] as String?) ?? 'CNY',
        thesisNote: map['thesis_note'] as String?,
        latestPriceScaled: (map['latest_price_scaled'] as num?)?.toInt(),
        dividendYieldBps: (map['dividend_yield_bps'] as num?)?.toInt() ?? 0,
      );
}


/// 内置常见股票/ETF 预设词库（39 只，清空演示数据后依然保留，供随时联想补全）
const List<SavedStockTemplate> kDefaultStockTemplates = [
  // A股 ETF（8 只）
  SavedStockTemplate(id: -1, symbol: '510300', name: '沪深300ETF', assetType: 'ETF', market: 'CN_A', currency: 'CNY', thesisNote: '一次买下中国最会赚钱的 300 家大公司，陪它们慢慢长大'),
  SavedStockTemplate(id: -2, symbol: '510500', name: '中证500ETF', assetType: 'ETF', market: 'CN_A', currency: 'CNY', thesisNote: '分散持有 500 家成长中的中型好公司'),
  SavedStockTemplate(id: -3, symbol: '588000', name: '科创50ETF', assetType: 'ETF', market: 'CN_A', currency: 'CNY', thesisNote: '集结中国最爱钻研硬科技的 50 家先锋公司'),
  SavedStockTemplate(id: -4, symbol: '159915', name: '创业板ETF', assetType: 'ETF', market: 'CN_A', currency: 'CNY', thesisNote: '打包新能源、医药与科技成长企业大篮子'),
  SavedStockTemplate(id: -5, symbol: '510880', name: '红利ETF', assetType: 'ETF', market: 'CN_A', currency: 'CNY', thesisNote: '专门挑选每年爱给股东发“零花钱（分红）”的稳健公司'),
  SavedStockTemplate(id: -6, symbol: '513100', name: '纳指ETF', assetType: 'ETF', market: 'CN_A', currency: 'CNY', thesisNote: '用人民币就能打包全球 100 家科技创新龙头'),
  SavedStockTemplate(id: -7, symbol: '513500', name: '标普500ETF', assetType: 'ETF', market: 'CN_A', currency: 'CNY', thesisNote: '把鸡蛋放进全球 500 个大篮子里，稳稳滚雪球'),
  SavedStockTemplate(id: -8, symbol: '518880', name: '黄金ETF', assetType: 'ETF', market: 'CN_A', currency: 'CNY', thesisNote: '像给小金库备一点闪闪发亮的黄金压箱底'),
  // A股 常见股票（6 只）
  SavedStockTemplate(id: -9, symbol: '600519', name: '贵州茅台', assetType: 'STOCK', market: 'CN_A', currency: 'CNY', thesisNote: '过年团聚大家都会想起的老字号，品牌护城河很深'),
  SavedStockTemplate(id: -10, symbol: '600036', name: '招商银行', assetType: 'STOCK', market: 'CN_A', currency: 'CNY', thesisNote: '服务贴心、口碑很好的零售银行'),
  SavedStockTemplate(id: -11, symbol: '601318', name: '中国平安', assetType: 'STOCK', market: 'CN_A', currency: 'CNY', thesisNote: '帮大家遮风挡雨的综合保险和金融大管家'),
  SavedStockTemplate(id: -12, symbol: '000333', name: '美的集团', assetType: 'STOCK', market: 'CN_A', currency: 'CNY', thesisNote: '家里空调、冰箱和电饭煲里常见到的好品牌'),
  SavedStockTemplate(id: -13, symbol: '300750', name: '宁德时代', assetType: 'STOCK', market: 'CN_A', currency: 'CNY', thesisNote: '给新能源汽车装上“大心脏”电池的全球龙头'),
  SavedStockTemplate(id: -14, symbol: '002594', name: '比亚迪', assetType: 'STOCK', market: 'CN_A', currency: 'CNY', thesisNote: '大街上越来越多的新能源汽车都是它造的'),
  // 港股（5 只）
  SavedStockTemplate(id: -15, symbol: '00700', name: '腾讯控股', assetType: 'STOCK', market: 'HK', currency: 'HKD', thesisNote: '大家每天聊天、听歌和玩游戏都会用到的好生意'),
  SavedStockTemplate(id: -16, symbol: '09988', name: '阿里巴巴', assetType: 'STOCK', market: 'HK', currency: 'HKD', thesisNote: '帮助千家万户网购和开店的超级大集市'),
  SavedStockTemplate(id: -17, symbol: '03690', name: '美团', assetType: 'STOCK', market: 'HK', currency: 'HKD', thesisNote: '饿了点外卖、周末找好玩的地方都会用到'),
  SavedStockTemplate(id: -18, symbol: '01810', name: '小米集团', assetType: 'STOCK', market: 'HK', currency: 'HKD', thesisNote: '做高性价比手机、智能家电和汽车的科技公司'),
  SavedStockTemplate(id: -19, symbol: '02800', name: '盈富基金', assetType: 'ETF', market: 'HK', currency: 'HKD', thesisNote: '一键买下香港最有代表性的一篮子大公司'),
  // 美股（6 只）
  SavedStockTemplate(id: -20, symbol: 'VOO', name: '标普500ETF', assetType: 'ETF', market: 'US', currency: 'USD', thesisNote: '巴菲特爷爷最推荐普通家庭长期持有的大篮子'),
  SavedStockTemplate(id: -21, symbol: 'QQQ', name: '纳指100ETF', assetType: 'ETF', market: 'US', currency: 'USD', thesisNote: '集合全球最爱创新的 100 家科技巨头'),
  SavedStockTemplate(id: -22, symbol: 'AAPL', name: '苹果', assetType: 'STOCK', market: 'US', currency: 'USD', thesisNote: '很多人每天都离不开的手机、平板和电脑公司'),
  SavedStockTemplate(id: -23, symbol: 'MSFT', name: '微软', assetType: 'STOCK', market: 'US', currency: 'USD', thesisNote: '爸爸妈妈上班写文档、做表格和用云服务离不开的公司'),
  SavedStockTemplate(id: -24, symbol: 'NVDA', name: '英伟达', assetType: 'STOCK', market: 'US', currency: 'USD', thesisNote: '为全世界人工智能和游戏提供“超级大脑”芯片'),
  SavedStockTemplate(id: -25, symbol: 'GOOGL', name: '谷歌', assetType: 'STOCK', market: 'US', currency: 'USD', thesisNote: '遇到不懂的问题大家常去搜一搜的科技公司'),
  // A股 高股息与红利 ETF（14 只）
  SavedStockTemplate(id: -26, symbol: '600900', name: '长江电力', assetType: 'STOCK', market: 'CN_A', currency: 'CNY', thesisNote: '水电站靠长江发电收电费，常年稳稳分红'),
  SavedStockTemplate(id: -27, symbol: '601088', name: '中国神华', assetType: 'STOCK', market: 'CN_A', currency: 'CNY', thesisNote: '煤电一体能源巨头，账上现金多、分红大方'),
  SavedStockTemplate(id: -28, symbol: '601398', name: '工商银行', assetType: 'STOCK', market: 'CN_A', currency: 'CNY', thesisNote: '大家耳熟能详的大银行，长期分红稳定'),
  SavedStockTemplate(id: -29, symbol: '601939', name: '建设银行', assetType: 'STOCK', market: 'CN_A', currency: 'CNY', thesisNote: '国家重点建设常见的大银行，分红稳健'),
  SavedStockTemplate(id: -30, symbol: '601288', name: '农业银行', assetType: 'STOCK', market: 'CN_A', currency: 'CNY', thesisNote: '网点遍布城乡的大银行，分红连续稳定'),
  SavedStockTemplate(id: -31, symbol: '601988', name: '中国银行', assetType: 'STOCK', market: 'CN_A', currency: 'CNY', thesisNote: '历史悠久的大银行，海外业务广、分红稳'),
  SavedStockTemplate(id: -32, symbol: '600941', name: '中国移动', assetType: 'STOCK', market: 'CN_A', currency: 'CNY', thesisNote: '大家打电话和上网都交话费，现金流很稳'),
  SavedStockTemplate(id: -33, symbol: '601728', name: '中国电信', assetType: 'STOCK', market: 'CN_A', currency: 'CNY', thesisNote: '宽带和手机网络老字号，分红稳步增长'),
  SavedStockTemplate(id: -34, symbol: '601857', name: '中国石油', assetType: 'STOCK', market: 'CN_A', currency: 'CNY', thesisNote: '油气能源供应大管家，盈利高时分红多'),
  SavedStockTemplate(id: -35, symbol: '600028', name: '中国石化', assetType: 'STOCK', market: 'CN_A', currency: 'CNY', thesisNote: '全国加油站和能源化工龙头，重视分红'),
  SavedStockTemplate(id: -36, symbol: '000651', name: '格力电器', assetType: 'STOCK', market: 'CN_A', currency: 'CNY', thesisNote: '空调家电老字号，常年高比例现金分红'),
  SavedStockTemplate(id: -37, symbol: '600377', name: '宁沪高速', assetType: 'STOCK', market: 'CN_A', currency: 'CNY', thesisNote: '连接大城市的高速路，每天稳稳收过路费'),
  SavedStockTemplate(id: -38, symbol: '601006', name: '大秦铁路', assetType: 'STOCK', market: 'CN_A', currency: 'CNY', thesisNote: '运煤主干铁路，生意简单、分红稳定'),
  SavedStockTemplate(id: -39, symbol: '512890', name: '红利低波ETF', assetType: 'ETF', market: 'CN_A', currency: 'CNY', thesisNote: '一篮子高股息又相对稳当的公司，省心收租'),
];

class SourceTag {
  const SourceTag({
    required this.id,
    required this.name,
    required this.relationshipType,
  });

  final int id;
  final String name;
  final String relationshipType;

  factory SourceTag.fromMap(Map<String, Object?> map) => SourceTag(
        id: map['id'] as int,
        name: map['name'] as String,
        relationshipType: map['relationship_type'] as String,
      );
}

class LedgerTxItem {
  const LedgerTxItem({
    required this.id,
    required this.childId,
    required this.childName,
    required this.txType,
    required this.amountMinor,
    required this.currency,
    required this.txDate,
    required this.accountName,
    required this.approvalStatus,
    this.sourceName,
    this.assetSymbol,
    this.assetName,
    this.assetType,
    this.stickerOrNote,
    this.confirmedBy,
    this.reversalOfTxId,
    this.reversalReason,
    this.isReversed = false,
  });

  final int id;
  final int childId;
  final String childName;
  final String txType;
  final int amountMinor;
  final String currency;
  final String txDate;
  final String accountName;
  final String approvalStatus;
  final String? sourceName;
  final String? assetSymbol;
  final String? assetName;
  final String? assetType;
  final String? stickerOrNote;
  final String? confirmedBy;
  final int? reversalOfTxId;
  final String? reversalReason;
  final bool isReversed;

  String? get assetLabel {
    if (assetType == null || assetType == 'CASH') return null;
    if (assetSymbol == null || assetName == null) return null;
    return '$assetSymbol · $assetName';
  }

  String get displayTitle {
    if (txType == 'REVERSAL') return '冲正记录 #$reversalOfTxId';
    if (txType == 'RED_ENVELOPE') return '${sourceName ?? '长辈'}红包';
    if (txType == 'DIVIDEND') {
      return assetLabel != null ? '分红 · $assetLabel' : (stickerOrNote ?? '结果了（分红）');
    }
    if (txType == 'INTEREST') return stickerOrNote ?? '利息/储蓄鼓励金';
    if (txType == 'BUY') {
      return assetLabel != null ? '买入 · $assetLabel' : (stickerOrNote ?? '买入名义持仓');
    }
    if (txType == 'SELL') {
      return assetLabel != null ? '卖出 · $assetLabel' : (stickerOrNote ?? '卖出名义持仓');
    }
    if (txType == 'TRANSFER') return stickerOrNote ?? '账户划转';
    return stickerOrNote ?? '零花钱支出';
  }
}

class HoldingSnapshot {
  const HoldingSnapshot({
    required this.assetId,
    required this.symbol,
    required this.name,
    required this.assetType,
    required this.market,
    required this.currency,
    required this.netQtyScaled,
    required this.costMinor,
    required this.closePriceScaled,
    required this.priceDate,
    required this.marketValueMinor,
    required this.dividendMinor,
    this.thesisNote,
    this.firstBuyDate,
    this.fxRateScaled = MoneyMath.fxScale,
    this.dividendYieldBps = 0,
  });

  final int assetId;
  final String symbol;
  final String name;
  final String assetType;
  final String market;
  final String currency;
  final int netQtyScaled;
  final int costMinor; // 已按汇率折算为 CNY 分
  final int closePriceScaled;
  final String priceDate;
  final int marketValueMinor; // 已按汇率折算为 CNY 分
  final int dividendMinor; // 已按汇率折算为 CNY 分
  final String? thesisNote;
  final String? firstBuyDate;
  final int fxRateScaled;
  final int dividendYieldBps;

  int get projectedAnnualDividendMinor =>
      MoneyMath.projectedDividendMinor(marketValueMinor: marketValueMinor, yieldBps: dividendYieldBps);

  String get displayLabel => '$symbol · $name';
  int get unrealizedPnlMinor => marketValueMinor - costMinor;
  double get growthRatio => costMinor <= 0 ? 0.5 : (marketValueMinor / costMinor).clamp(0.08, 1.4);

  int get daysHeld {
    if (firstBuyDate == null || firstBuyDate!.isEmpty) return 0;
    final dt = DateTime.tryParse(firstBuyDate!);
    if (dt == null) return 0;
    final now = DateTime.now();
    final diff = DateTime(now.year, now.month, now.day).difference(DateTime(dt.year, dt.month, dt.day)).inDays;
    return diff < 0 ? 0 : diff;
  }

  String get dividendAnchorText => MoneyMath.dividendLifeAnchor(dividendMinor);
}

class GoalItem {
  const GoalItem({
    required this.id,
    required this.childId,
    required this.title,
    required this.goalKind,
    required this.targetMinor,
    required this.savedMinor,
    required this.status,
  });

  final int id;
  final int childId;
  final String title;
  final String goalKind; // 'ASSET' 会生钱 / 'CONSUMPTION' 纯消耗
  final int targetMinor;
  final int savedMinor;
  final String status;

  bool get isAssetGoal => goalKind == 'ASSET';
  double get progress => (savedMinor / targetMinor).clamp(0.0, 1.0);

  factory GoalItem.fromMap(Map<String, Object?> map) => GoalItem(
        id: map['id'] as int,
        childId: map['child_id'] as int,
        title: map['title'] as String,
        goalKind: (map['goal_kind'] as String?) ?? 'CONSUMPTION',
        targetMinor: map['target_amount_minor'] as int,
        savedMinor: map['saved_amount_minor'] as int,
        status: map['status'] as String,
      );
}

class LiabilityItem {
  const LiabilityItem({
    required this.id,
    required this.childId,
    required this.title,
    required this.principalMinor,
    required this.repaidMinor,
    required this.rateBps,
    required this.currency,
    required this.status,
    this.dueDate,
    this.note,
    this.createdAt,
    this.paidOffAt,
  });

  final int id;
  final int childId;
  final String title;
  final int principalMinor;
  final int repaidMinor;
  final int rateBps;
  final String currency;
  final String status; // 'ACTIVE' / 'PAID_OFF'
  final String? dueDate;
  final String? note;
  final String? createdAt;
  final String? paidOffAt;

  bool get isPaidOff => status == 'PAID_OFF' || repaidMinor >= principalMinor;
  int get remainingMinor => (principalMinor - repaidMinor).clamp(0, principalMinor);
  double get progress => principalMinor <= 0 ? 1.0 : (repaidMinor / principalMinor).clamp(0.0, 1.0);

  factory LiabilityItem.fromMap(Map<String, Object?> map) => LiabilityItem(
        id: map['id'] as int,
        childId: map['child_id'] as int,
        title: map['title'] as String,
        principalMinor: (map['principal_minor'] as num).toInt(),
        repaidMinor: ((map['repaid_minor'] as num?)?.toInt() ?? 0),
        rateBps: ((map['rate_bps'] as num?)?.toInt() ?? 0),
        currency: (map['currency'] as String?) ?? 'CNY',
        status: (map['status'] as String?) ?? 'ACTIVE',
        dueDate: map['due_date'] as String?,
        note: map['note'] as String?,
        createdAt: map['created_at'] as String?,
        paidOffAt: map['paid_off_at'] as String?,
      );
}

class FxRateInfo {
  const FxRateInfo({
    required this.baseCurrency,
    required this.quoteCurrency,
    required this.rateScaled,
    required this.rateDate,
  });

  final String baseCurrency;
  final String quoteCurrency;
  final int rateScaled;
  final String rateDate;
}


class PointsLedgerItem {
  const PointsLedgerItem({
    required this.id,
    required this.childId,
    required this.pointsDelta,
    required this.category,
    this.note,
    required this.txDate,
    this.redeemedTxId,
    this.createdAt,
  });

  final int id;
  final int childId;
  final int pointsDelta;
  final String category; // CHORE/HOMEWORK/GOOD_GRADE/TEACHER_PRAISE/OTHER/REDEEM
  final String? note;
  final String txDate;
  final int? redeemedTxId;
  final String? createdAt;

  bool get isRedeem => category == 'REDEEM';
  bool get isPenalty => category == 'PENALTY';

  String get categoryLabel => categoryLabelOf(category);

  static String categoryLabelOf(String cat) {
    switch (cat) {
      case 'CHORE':
        return '做家务';
      case 'HOMEWORK':
        return '提前完成作业';
      case 'GOOD_GRADE':
        return '取得好成绩';
      case 'TEACHER_PRAISE':
        return '老师表扬';
      case 'REDEEM':
        return '兑换现金';
      case 'PENALTY':
        return '约定扣分';
      default:
        return '其他';
    }
  }

  static String categoryEmojiOf(String cat) {
    switch (cat) {
      case 'CHORE':
        return '🧹';
      case 'HOMEWORK':
        return '📚';
      case 'GOOD_GRADE':
        return '🏆';
      case 'TEACHER_PRAISE':
        return '🌟';
      case 'REDEEM':
        return '💰';
      case 'PENALTY':
        return '🫧';
      default:
        return '✨';
    }
  }

  factory PointsLedgerItem.fromMap(Map<String, Object?> map) => PointsLedgerItem(
        id: map['id'] as int,
        childId: map['child_id'] as int,
        pointsDelta: (map['points_delta'] as num).toInt(),
        category: (map['category'] as String?) ?? 'OTHER',
        note: map['note'] as String?,
        txDate: (map['tx_date'] as String?) ?? '',
        redeemedTxId: (map['redeemed_tx_id'] as num?)?.toInt(),
        createdAt: map['created_at'] as String?,
      );
}

class ChildOverview {
  const ChildOverview({
    required this.child,
    required this.cashMinor,
    required this.stockMinor,
    required this.etfMinor,
    required this.liabilitiesMinor,
    required this.totalDividendMinor,
    required this.totalGrowthMinor,
    required this.pendingCount,
    required this.recentTransactions,
    required this.holdings,
    required this.goals,
    required this.liabilities,
    required this.paidOffLiabilitiesCount,
    required this.yearRedEnvelopeMinor,
    required this.yearDividendMinor,
    this.pointsBalance = 0,
    this.pointsRateMinor = 100,
    this.recentPoints = const [],
  });

  final ChildProfile child;
  final int cashMinor;
  final int stockMinor;
  final int etfMinor;
  final int liabilitiesMinor;
  final int totalDividendMinor;
  final int totalGrowthMinor;
  final int pendingCount;
  final List<LedgerTxItem> recentTransactions;
  final List<HoldingSnapshot> holdings;
  final List<GoalItem> goals;
  final List<LiabilityItem> liabilities;
  final int paidOffLiabilitiesCount;
  final int yearRedEnvelopeMinor;
  final int yearDividendMinor;
  final int pointsBalance;
  final int pointsRateMinor;
  final List<PointsLedgerItem> recentPoints;

  int get pointsCashValueMinor => pointsBalance * pointsRateMinor;

  int get totalAssetsMinor => cashMinor + stockMinor + etfMinor;
  int get netAssetsMinor => totalAssetsMinor - liabilitiesMinor;
  List<LiabilityItem> get activeLiabilities => liabilities.where((l) => !l.isPaidOff).toList();
  int get projectedAnnualDividendMinor => holdings.fold<int>(0, (s, h) => s + h.projectedAnnualDividendMinor);
  int get projectedMonthlyDividendMinor => projectedAnnualDividendMinor <= 0 ? 0 : (projectedAnnualDividendMinor + 6) ~/ 12;
}

class FamilyOverview {
  const FamilyOverview({
    required this.childrenOverviews,
    required this.totalFamilyAssetsMinor,
    required this.totalFamilyLiabilitiesMinor,
    required this.totalPendingCount,
    required this.fxRates,
    this.pointsRateMinor = 100,
  });

  final List<ChildOverview> childrenOverviews;
  final int totalFamilyAssetsMinor;
  final int totalFamilyLiabilitiesMinor;
  final int totalPendingCount;
  final List<FxRateInfo> fxRates;
  final int pointsRateMinor;

  int get totalFamilyNetAssetsMinor => totalFamilyAssetsMinor - totalFamilyLiabilitiesMinor;
}

/// 礼物目录项（家长配置，孩子可用积分或现金兑换）
class GiftItem {
  const GiftItem({
    required this.id,
    required this.name,
    required this.emoji,
    this.description,
    required this.pointsCost,
    required this.cashMinorCost,
    required this.stock,
    required this.isActive,
    required this.sortOrder,
    this.createdAt,
  });

  final int id;
  final String name;
  final String emoji;
  final String? description;
  final int pointsCost;
  final int cashMinorCost;
  final int stock; // -1 = 不限量
  final bool isActive;
  final int sortOrder;
  final String? createdAt;

  bool get hasPointsOption => pointsCost > 0;
  bool get hasCashOption => cashMinorCost > 0;
  bool get isUnlimited => stock < 0;
  bool get inStock => isUnlimited || stock > 0;

  String get costLabel {
    final parts = <String>[];
    if (hasPointsOption) parts.add('$pointsCost 积分');
    if (hasCashOption) parts.add(MoneyMath.formatMinor(cashMinorCost));
    if (parts.isEmpty) return '—';
    // 方案 B：两项都有时为「且」关系，兑换时同时扣除
    return parts.join(' + ');
  }

  factory GiftItem.fromMap(Map<String, Object?> map) => GiftItem(
        id: map['id'] as int,
        name: (map['name'] as String?) ?? '',
        emoji: (map['emoji'] as String?) ?? '🎁',
        description: map['description'] as String?,
        pointsCost: (map['points_cost'] as num?)?.toInt() ?? 0,
        cashMinorCost: (map['cash_minor_cost'] as num?)?.toInt() ?? 0,
        stock: (map['stock'] as num?)?.toInt() ?? -1,
        isActive: ((map['is_active'] as num?)?.toInt() ?? 1) == 1,
        sortOrder: (map['sort_order'] as num?)?.toInt() ?? 0,
        createdAt: map['created_at'] as String?,
      );
}

/// 礼物兑换记录
class GiftRedemptionItem {
  const GiftRedemptionItem({
    required this.id,
    required this.childId,
    required this.giftId,
    required this.giftName,
    required this.giftEmoji,
    required this.pointsUsed,
    required this.cashMinorUsed,
    this.accountId,
    this.txId,
    this.pointsLedgerId,
    this.note,
    required this.redeemedAt,
  });

  final int id;
  final int childId;
  final int giftId;
  final String giftName;
  final String giftEmoji;
  final int pointsUsed;
  final int cashMinorUsed;
  final int? accountId;
  final int? txId;
  final int? pointsLedgerId;
  final String? note;
  final String redeemedAt;

  String get payLabel {
    final parts = <String>[];
    if (pointsUsed > 0) parts.add('-$pointsUsed 积分');
    if (cashMinorUsed > 0) parts.add('-${MoneyMath.formatMinor(cashMinorUsed)}');
    return parts.isEmpty ? '—' : parts.join(' · ');
  }

  factory GiftRedemptionItem.fromMap(Map<String, Object?> map) => GiftRedemptionItem(
        id: map['id'] as int,
        childId: map['child_id'] as int,
        giftId: map['gift_id'] as int,
        giftName: (map['gift_name'] as String?) ?? '',
        giftEmoji: (map['gift_emoji'] as String?) ?? '🎁',
        pointsUsed: (map['points_used'] as num?)?.toInt() ?? 0,
        cashMinorUsed: (map['cash_minor_used'] as num?)?.toInt() ?? 0,
        accountId: (map['account_id'] as num?)?.toInt(),
        txId: (map['tx_id'] as num?)?.toInt(),
        pointsLedgerId: (map['points_ledger_id'] as num?)?.toInt(),
        note: map['note'] as String?,
        redeemedAt: (map['redeemed_at'] as String?) ?? '',
      );
}
