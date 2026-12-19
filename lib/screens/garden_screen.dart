import 'package:flutter/material.dart';
import '../models/ledger_models.dart';
import '../theme/app_theme.dart';
import '../widgets/warm_cards.dart';

class GardenScreen extends StatelessWidget {
  const GardenScreen({super.key, required this.overview});

  final ChildOverview overview;

  @override
  Widget build(BuildContext context) {
    final investTotal = overview.stockMinor + overview.etfMinor;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
      children: [
        SoftCard(
          color: AppColors.goalBg,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: const Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.verified_user_rounded, size: 18, color: AppColors.growTeal),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  '小股东花园：每份股票/ETF 都是陪好公司一起长大；每 50 元分红约够买 1 本绘本。',
                  style: TextStyle(fontSize: 13, color: AppColors.inkSlate, height: 1.4),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        SoftCard(
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${overview.child.name}的投资花园', style: const TextStyle(fontSize: 13, color: AppColors.inkMuted)),
                  const SizedBox(height: 4),
                  Text(
                    MoneyMath.formatMinor(investTotal),
                    style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700, color: AppColors.inkSlate),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '累计下蛋：${MoneyMath.dividendLifeAnchor(overview.totalDividendMinor)}',
                    style: const TextStyle(fontSize: 11.5, color: AppColors.cashIcon, fontWeight: FontWeight.w600),
                  ),
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  StatusBadge(
                    text: '结果了 ${MoneyMath.formatMinor(overview.totalDividendMinor, signed: true)}',
                    bg: AppColors.cashBg,
                    fg: AppColors.cashIcon,
                  ),
                  const SizedBox(height: 6),
                  StatusBadge(
                    text: overview.totalGrowthMinor >= 0
                        ? '长高了 ${MoneyMath.formatMinor(overview.totalGrowthMinor, signed: true)}'
                        : '暂歇 ${MoneyMath.formatMinor(overview.totalGrowthMinor)}',
                    bg: AppColors.goalBg,
                    fg: AppColors.growTeal,
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        if (overview.holdings.isEmpty)
          const SoftCard(
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Center(
                child: Text('花园里还没有种下股票或 ETF，可在家长代管台新增标的并录入。', style: TextStyle(fontSize: 13, color: AppColors.inkMuted)),
              ),
            ),
          )
        else
          for (final h in overview.holdings) ...[
            _HoldingCard(holding: h, investTotal: investTotal),
            const SizedBox(height: 12),
          ],
      ],
    );
  }
}

class _HoldingCard extends StatelessWidget {
  const _HoldingCard({required this.holding, required this.investTotal});

  final HoldingSnapshot holding;
  final int investTotal;

  @override
  Widget build(BuildContext context) {
    final isEtf = holding.assetType == 'ETF';
    final bg = isEtf ? AppColors.etfBg : AppColors.stockBg;
    final iconColor = isEtf ? AppColors.etfIcon : AppColors.stockIcon;
    final sharePct = investTotal > 0 ? holding.marketValueMinor / investTotal : 0.0;

    return SoftCard(
      color: bg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: const Color(0xC2FFFFFF),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  isEtf ? Icons.shopping_basket_rounded : Icons.park_rounded,
                  color: iconColor,
                  size: 20,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      holding.displayLabel,
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      '${isEtf ? 'ETF' : '股票'} · ${holding.market} · ${MoneyMath.formatShares(holding.netQtyScaled)} 份 · 现价 ${holding.currency} ${MoneyMath.formatPrice(holding.closePriceScaled)}',
                      style: const TextStyle(fontSize: 11.5, color: AppColors.inkMuted),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    MoneyMath.formatMinor(holding.marketValueMinor),
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                  ),
                  Text(
                    '成本 ${MoneyMath.formatMinor(holding.costMinor)}',
                    style: const TextStyle(fontSize: 11, color: AppColors.inkMuted),
                  ),
                ],
              ),
            ],
          ),
          if (holding.thesisNote != null && holding.thesisNote!.trim().isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: const Color(0xB8FFFFFF),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                '💡 ${holding.thesisNote!.trim()}',
                style: const TextStyle(fontSize: 12.5, color: AppColors.inkSlate, height: 1.35),
              ),
            ),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              StatusBadge(
                text: holding.unrealizedPnlMinor >= 0
                    ? '长高了 ${MoneyMath.formatMinor(holding.unrealizedPnlMinor, signed: true)}'
                    : '蹲一蹲 ${MoneyMath.formatMinor(holding.unrealizedPnlMinor)}',
                bg: const Color(0xC8FFFFFF),
                fg: holding.unrealizedPnlMinor >= 0 ? AppColors.growTeal : AppColors.growOrange,
              ),
              StatusBadge(
                text: '已陪伴 ${holding.daysHeld} 天',
                bg: const Color(0xC8FFFFFF),
                fg: AppColors.inkSlate,
              ),
              if (holding.dividendMinor > 0)
                StatusBadge(
                  text: '下蛋 ${MoneyMath.formatMinor(holding.dividendMinor)} · ${holding.dividendAnchorText}',
                  bg: AppColors.cashBg,
                  fg: AppColors.cashIcon,
                ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(child: GrowthProgressBar(progress: sharePct, height: 8)),
              const SizedBox(width: 8),
              Text(
                '占比 ${(sharePct * 100).round()}%',
                style: const TextStyle(fontSize: 11.5, color: AppColors.inkMuted, fontWeight: FontWeight.w500),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
