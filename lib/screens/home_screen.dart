import 'package:flutter/material.dart';
import '../data/ledger_repository.dart';
import '../models/ledger_models.dart';
import '../theme/app_theme.dart';
import '../widgets/warm_cards.dart';
import 'gift_shop_screen.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({
    super.key,
    required this.children,
    required this.overview,
    required this.onSelectChild,
    required this.onAddChild,
    this.repository,
    this.onChanged,
  });

  final List<ChildProfile> children;
  final ChildOverview overview;
  final ValueChanged<int> onSelectChild;
  final VoidCallback onAddChild;
  final LedgerRepository? repository;
  final Future<void> Function()? onChanged;

  @override
  Widget build(BuildContext context) {
    final daysLeft = overview.child.daysUntilHandover();
    final hasDebt = overview.liabilitiesMinor > 0;
    final totalPositive = overview.cashMinor + overview.stockMinor + overview.etfMinor;
    final cashRatio = totalPositive > 0 ? overview.cashMinor / totalPositive : 0.0;
    final stockRatio = totalPositive > 0 ? overview.stockMinor / totalPositive : 0.0;
    final etfRatio = totalPositive > 0 ? overview.etfMinor / totalPositive : 0.0;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 108),
      children: [
        // 顶部品牌小徽章 + 圆润孩子切换胶囊 + 18 岁交接倒计时胶囊
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(11),
                  boxShadow: AppColors.softShadow,
                ),
                clipBehavior: Clip.antiAlias,
                child: Image.asset(
                  'assets/icon/app_icon.png',
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => Container(
                    color: AppColors.coralStart,
                    child: const Icon(Icons.savings_rounded, color: Colors.white, size: 18),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              for (final c in children) ...[
                _ChildPill(
                  child: c,
                  selected: c.id == overview.child.id,
                  onTap: () => onSelectChild(c.id),
                ),
                const SizedBox(width: 8),
              ],
              GestureDetector(
                onTap: onAddChild,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                  decoration: BoxDecoration(
                    color: AppColors.creamCard,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: const Color(0x88FFFFFF)),
                    boxShadow: AppColors.softShadow,
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.add_rounded, size: 16, color: AppColors.inkSlate),
                      SizedBox(width: 2),
                      Text('添加孩子', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.inkSlate)),
                    ],
                  ),
                ),
              ),
              if (daysLeft != null) ...[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                  decoration: BoxDecoration(
                    color: AppColors.cashBg,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: const Color(0x99FFFFFF)),
                  ),
                  child: Text(
                    '🎂 18岁倒计时 $daysLeft天',
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.cashIcon),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),
        // 暖橙→珊瑚红渐变主卡：多层柔和光晕装饰 + 玻璃感胶囊 + 净资产清晰层级
        Container(
          width: double.infinity,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            gradient: AppColors.kidsHeroGradient,
            borderRadius: BorderRadius.circular(26),
            boxShadow: AppColors.heroShadow,
          ),
          child: Stack(
            children: [
              const Positioned(
                top: -42,
                right: -30,
                child: GlowOrb(size: 160, color: Color(0x40FFFFFF)),
              ),
              const Positioned(
                bottom: -54,
                left: -26,
                child: GlowOrb(size: 150, color: Color(0x2EFFD7A8)),
              ),
              const Positioned(
                top: 28,
                right: 76,
                child: GlowOrb(size: 48, color: Color(0x28FFFFFF)),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 20, 22, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          '${overview.child.avatarEmoji} ${overview.child.name}的净资产',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.2,
                          ),
                        ),
                        _GlassCapsule(
                          text: overview.totalGrowthMinor >= 0
                              ? '✨ 长高了 ${MoneyMath.formatMinor(overview.totalGrowthMinor, signed: true)}'
                              : '🌱 慢慢长大 ${MoneyMath.formatMinor(overview.totalGrowthMinor)}',
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      MoneyMath.formatMinor(overview.netAssetsMinor),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 38,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.9,
                        height: 1.05,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        _GlassCapsule(
                          text: '总资产 ${MoneyMath.formatMinor(overview.totalAssetsMinor)}',
                          bg: const Color(0x28FFFFFF),
                        ),
                        _GlassCapsule(
                          text: hasDebt
                              ? '小借条 -${MoneyMath.formatMinor(overview.liabilitiesMinor)}'
                              : '0 负债，真棒！',
                          bg: hasDebt ? const Color(0x45FFF9F2) : const Color(0x32FFFFFF),
                        ),
                        _GlassCapsule(
                          text: '⭐ ${overview.pointsBalance} 积分',
                          bg: const Color(0x30FFFFFF),
                        ),
                        if (daysLeft != null)
                          _GlassCapsule(
                            text: '交接倒计时 $daysLeft天',
                            bg: const Color(0x24FFFFFF),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      '净资产 = 资产 − 负债 · 交接日 ${overview.child.handoverDate ?? '未设置'}',
                      style: const TextStyle(color: Color(0xE0FFFFFF), fontSize: 11.5, letterSpacing: 0.1),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        // 三口袋紧凑卡片：柔和渐变图标 + 占比百分比 + 底部细进度条
        Row(
          children: [
            Expanded(
              child: PocketCard(
                icon: Icons.savings_rounded,
                iconColor: AppColors.cashIcon,
                iconGradient: AppColors.cashIconGradient,
                bgColor: AppColors.cashBg,
                label: '现金口袋',
                amountText: MoneyMath.formatMinor(overview.cashMinor),
                shareRatio: cashRatio,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: PocketCard(
                icon: Icons.park_rounded,
                iconColor: AppColors.stockIcon,
                iconGradient: AppColors.stockIconGradient,
                bgColor: AppColors.stockBg,
                label: '股票小树',
                amountText: MoneyMath.formatMinor(overview.stockMinor),
                shareRatio: stockRatio,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: PocketCard(
                icon: Icons.shopping_basket_rounded,
                iconColor: AppColors.etfIcon,
                iconGradient: AppColors.etfIconGradient,
                bgColor: AppColors.etfBg,
                label: 'ETF 果篮',
                amountText: MoneyMath.formatMinor(overview.etfMinor),
                shareRatio: etfRatio,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        PointsStarCard(
          pointsBalance: overview.pointsBalance,
          pointsRateMinor: overview.pointsRateMinor,
          recentPoints: overview.recentPoints,
          maxItems: 3,
        ),
        if (repository != null && onChanged != null) ...[
          const SizedBox(height: 12),
          SoftCard(
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => GiftShopScreen(
                    repository: repository!,
                    overview: overview,
                    onChanged: onChanged!,
                  ),
                ),
              );
            },
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFFFFF0E0), Color(0xFFFFE4C8)],
            ),
            borderColor: const Color(0x88FFFFFF),
            radius: 20,
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFF8F0),
                    borderRadius: BorderRadius.circular(12),
                    boxShadow: const [
                      BoxShadow(color: Color(0x142B3A55), blurRadius: 6, offset: Offset(0, 2)),
                    ],
                  ),
                  child: const Text('🎁', style: TextStyle(fontSize: 22)),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('礼物商店', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                      SizedBox(height: 2),
                      Text('积分 + 现金组合兑换心仪礼物', style: TextStyle(fontSize: 12.5, color: AppColors.inkMuted)),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right_rounded, color: AppColors.inkMuted),
              ],
            ),
          ),
        ],
        if (overview.activeLiabilities.isNotEmpty) ...[
          const SizedBox(height: 12),
          SoftCard(
            color: AppColors.pendingBg,
            borderColor: AppColors.pendingBorder,
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.receipt_long_rounded, size: 18, color: AppColors.pendingInk),
                    const SizedBox(width: 6),
                    Text(
                      '负债小口袋（${overview.activeLiabilities.length} 张小借条）',
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.pendingInk),
                    ),
                    const Spacer(),
                    Text(
                      '-${MoneyMath.formatMinor(overview.liabilitiesMinor)}',
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.pendingInk),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                for (final l in overview.activeLiabilities) ...[
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${l.title}（已还 ${MoneyMath.formatMinor(l.repaidMinor)} / ${MoneyMath.formatMinor(l.principalMinor)}）',
                          style: const TextStyle(fontSize: 12.5, color: AppColors.inkSlate),
                        ),
                      ),
                      Text(
                        '剩 ${MoneyMath.formatMinor(l.remainingMinor)}',
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.pendingInk),
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  GrowthProgressBar(progress: l.progress, height: 7),
                  const SizedBox(height: 6),
                ],
              ],
            ),
          ),
        ],
        const SizedBox(height: 16),
        // 最近流水
        SoftCard(
          radius: 22,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('最近账本故事', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                  StatusBadge(
                    text: overview.pendingCount > 0 ? '待确认 ${overview.pendingCount}' : '全部已确认',
                    bg: overview.pendingCount > 0 ? AppColors.pendingBg : AppColors.goalBg,
                    fg: overview.pendingCount > 0 ? AppColors.pendingInk : AppColors.growTeal,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (overview.recentTransactions.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Center(
                    child: Text('还没有记录哦，点底部中间 + 记下第一笔红包吧', style: TextStyle(fontSize: 13, color: AppColors.inkMuted)),
                  ),
                )
              else
                for (var i = 0; i < overview.recentTransactions.length && i < 6; i++) ...[
                  if (i > 0) ...[
                    const SizedBox(height: 10),
                    const DashedDivider(),
                    const SizedBox(height: 10),
                  ],
                  _TxRow(item: overview.recentTransactions[i]),
                ],
            ],
          ),
        ),
      ],
    );
  }
}

class _GlassCapsule extends StatelessWidget {
  const _GlassCapsule({
    required this.text,
    this.bg = const Color(0x36FFFFFF),
  });

  final String text;
  final Color bg;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: const Color(0x45FFFFFF), width: 0.8),
      ),
      child: Text(
        text,
        style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w600),
      ),
    );
  }
}

class _ChildPill extends StatelessWidget {
  const _ChildPill({required this.child, required this.selected, required this.onTap});

  final ChildProfile child;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.parseHex(child.themeColor);
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6.5),
        decoration: BoxDecoration(
          color: selected ? accent : AppColors.creamCard,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: selected ? const Color(0x50FFFFFF) : const Color(0x88FFFFFF),
            width: 1,
          ),
          boxShadow: AppColors.softShadow,
        ),
        child: Row(
          children: [
            Text(child.avatarEmoji, style: const TextStyle(fontSize: 14)),
            const SizedBox(width: 5),
            Text(
              child.name,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: selected ? Colors.white : AppColors.inkSlate,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TxRow extends StatelessWidget {
  const _TxRow({required this.item});

  final LedgerTxItem item;

  @override
  Widget build(BuildContext context) {
    final isPending = item.approvalStatus == 'pending_parent';
    final isInflow = item.amountMinor >= 0;
    final amountColor = item.isReversed || item.txType == 'REVERSAL'
        ? AppColors.inkMuted
        : (isInflow ? AppColors.growTeal : AppColors.growOrange);

    final badgeText = item.isReversed
        ? '已冲正'
        : (item.txType == 'REVERSAL'
            ? '冲正单'
            : (isPending ? '待确认' : '已确认'));
    final badgeBg = item.isReversed || item.txType == 'REVERSAL'
        ? AppColors.softTrack
        : (isPending ? AppColors.pendingBg : AppColors.goalBg);
    final badgeFg = item.isReversed || item.txType == 'REVERSAL'
        ? AppColors.inkMuted
        : (isPending ? AppColors.pendingInk : AppColors.growTeal);

    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      item.displayTitle,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: item.isReversed ? AppColors.inkMuted : AppColors.inkSlate,
                        decoration: item.isReversed ? TextDecoration.lineThrough : null,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 6),
                  StatusBadge(text: badgeText, bg: badgeBg, fg: badgeFg),
                ],
              ),
              const SizedBox(height: 4),
              Wrap(
                spacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text('${item.txDate} · ${item.accountName}', style: const TextStyle(fontSize: 12, color: AppColors.inkMuted)),
                  if (item.sourceName != null)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                      decoration: BoxDecoration(
                        color: AppColors.cashBg,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(item.sourceName!, style: const TextStyle(fontSize: 11, color: AppColors.cashIcon)),
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Text(
          MoneyMath.formatMinor(item.amountMinor, signed: true),
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: amountColor),
        ),
      ],
    );
  }
}
