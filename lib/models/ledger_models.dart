/// 整数精度与多孩账本强类型模型（杜绝浮点金额误差）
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
  });

  final int id;
  final String symbol;
  final String name;
  final String assetType;
  final String market;
  final String currency;

  String get displayLabel => '$symbol · $name';

  factory AssetInfo.fromMap(Map<String, Object?> map) => AssetInfo(
        id: map['id'] as int,
        symbol: map['symbol'] as String,
        name: map['name'] as String,
        assetType: map['asset_type'] as String,
        market: (map['market'] as String?) ?? 'CN_A',
        currency: map['currency'] as String,
      );
}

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
  });

  final int assetId;
  final String symbol;
  final String name;
  final String assetType;
  final String market;
  final String currency;
  final int netQtyScaled;
  final int costMinor;
  final int closePriceScaled;
  final String priceDate;
  final int marketValueMinor;
  final int dividendMinor;

  String get displayLabel => '$symbol · $name';
  int get unrealizedPnlMinor => marketValueMinor - costMinor;
  double get growthRatio => costMinor <= 0 ? 0.5 : (marketValueMinor / costMinor).clamp(0.08, 1.4);
}

class GoalItem {
  const GoalItem({
    required this.id,
    required this.childId,
    required this.title,
    required this.targetMinor,
    required this.savedMinor,
    required this.status,
  });

  final int id;
  final int childId;
  final String title;
  final int targetMinor;
  final int savedMinor;
  final String status;

  double get progress => (savedMinor / targetMinor).clamp(0.0, 1.0);

  factory GoalItem.fromMap(Map<String, Object?> map) => GoalItem(
        id: map['id'] as int,
        childId: map['child_id'] as int,
        title: map['title'] as String,
        targetMinor: map['target_amount_minor'] as int,
        savedMinor: map['saved_amount_minor'] as int,
        status: map['status'] as String,
      );
}

class ChildOverview {
  const ChildOverview({
    required this.child,
    required this.cashMinor,
    required this.stockMinor,
    required this.etfMinor,
    required this.totalDividendMinor,
    required this.totalGrowthMinor,
    required this.pendingCount,
    required this.recentTransactions,
    required this.holdings,
    required this.goals,
  });

  final ChildProfile child;
  final int cashMinor;
  final int stockMinor;
  final int etfMinor;
  final int totalDividendMinor;
  final int totalGrowthMinor;
  final int pendingCount;
  final List<LedgerTxItem> recentTransactions;
  final List<HoldingSnapshot> holdings;
  final List<GoalItem> goals;

  int get totalAssetsMinor => cashMinor + stockMinor + etfMinor;
}

class FamilyOverview {
  const FamilyOverview({
    required this.childrenOverviews,
    required this.totalFamilyAssetsMinor,
    required this.totalPendingCount,
  });

  final List<ChildOverview> childrenOverviews;
  final int totalFamilyAssetsMinor;
  final int totalPendingCount;
}
