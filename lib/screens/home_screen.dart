import 'package:flutter/material.dart';
import '../models/ledger_models.dart';
import '../theme/app_theme.dart';
import '../widgets/warm_cards.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({
    super.key,
    required this.children,
    required this.overview,
    required this.onSelectChild,
    required this.onAddChild,
  });

  final List<ChildProfile> children;
  final ChildOverview overview;
  final ValueChanged<int> onSelectChild;
  final VoidCallback onAddChild;

  @override
  Widget build(BuildContext context) {
    final daysLeft = overview.child.daysUntilHandover();
    final hasDebt = overview.liabilitiesMinor > 0;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
      children: [
        // 顶部圆润孩子切换胶囊 + 18 岁交接倒计时胶囊
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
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
                    boxShadow: AppColors.softShadow,
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.add_rounded, size: 16, color: AppColors.inkSlate),
                      SizedBox(width: 2),
                      Text('添加孩子', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: AppColors.inkSlate)),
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
                  ),
                  child: Text(
                    '18岁倒计时 $daysLeft天',
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.cashIcon),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),
        // 暖橙→珊瑚红渐变主卡：清晰展示 净资产 = 资产 - 负债
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(
            gradient: AppColors.kidsHeroGradient,
            borderRadius: BorderRadius.circular(24),
            boxShadow: AppColors.fabShadow,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '${overview.child.avatarEmoji} ${overview.child.name}的净资产',
                    style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w500),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: const Color(0x36FFFFFF),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      overview.totalGrowthMinor >= 0
                          ? '长高了 ${MoneyMath.formatMinor(overview.totalGrowthMinor, signed: true)}'
                          : '慢慢长大 ${MoneyMath.formatMinor(overview.totalGrowthMinor)}',
                      style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                MoneyMath.formatMinor(overview.netAssetsMinor),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 34,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.6,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                    decoration: BoxDecoration(
                      color: const Color(0x2EFFFFFF),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '总资产 ${MoneyMath.formatMinor(overview.totalAssetsMinor)}',
                      style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w500),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                    decoration: BoxDecoration(
                      color: hasDebt ? const Color(0x45FFF9F2) : const Color(0x2EFFFFFF),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      hasDebt
                          ? '小借条 -${MoneyMath.formatMinor(overview.liabilitiesMinor)}'
                          : '0 负债，真棒！',
                      style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                '净资产 = 资产 − 负债 · 交接日 ${overview.child.handoverDate ?? '未设置'}',
                style: const TextStyle(color: Color(0xE0FFFFFF), fontSize: 11.5),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        // 三口袋紧凑卡片
        Row(
          children: [
            Expanded(
              child: PocketCard(
                icon: Icons.savings_rounded,
                iconColor: AppColors.cashIcon,
                bgColor: AppColors.cashBg,
                label: '现金口袋',
                amountText: MoneyMath.formatMinor(overview.cashMinor),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: PocketCard(
                icon: Icons.park_rounded,
                iconColor: AppColors.stockIcon,
                bgColor: AppColors.stockBg,
                label: '股票小树',
                amountText: MoneyMath.formatMinor(overview.stockMinor),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: PocketCard(
                icon: Icons.shopping_basket_rounded,
                iconColor: AppColors.etfIcon,
                bgColor: AppColors.etfBg,
                label: 'ETF 果篮',
                amountText: MoneyMath.formatMinor(overview.etfMinor),
              ),
            ),
          ],
        ),
        if (overview.activeLiabilities.isNotEmpty) ...[
          const SizedBox(height: 12),
          SoftCard(
            color: AppColors.pendingBg,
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
                  const SizedBox(height: 4),
                  GrowthProgressBar(progress: l.progress, height: 6),
                  const SizedBox(height: 6),
                ],
              ],
            ),
          ),
        ],
        const SizedBox(height: 16),
        // 最近流水
        SoftCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('最近账本故事', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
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
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? accent : AppColors.creamCard,
          borderRadius: BorderRadius.circular(999),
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
