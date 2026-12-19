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
                  '监护人代持名义持仓，仅作确权留痕，按收盘价更新；每项资产均清晰标明股票/ETF 代码与名称。',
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
                      holding.displayLabel, // 例如：510300 · 沪深300ETF / 600519 · 贵州茅台
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      '${isEtf ? 'ETF' : '股票'} · ${holding.market} · ${MoneyMath.formatShares(holding.netQtyScaled)} 份 · 收盘 ¥${MoneyMath.formatPrice(holding.closePriceScaled)}',
                      style: const TextStyle(fontSize: 12, color: AppColors.inkMuted),
                    ),
                  ],
                ),
              ),
              Text(
                MoneyMath.formatMinor(holding.marketValueMinor),
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              StatusBadge(
                text: holding.unrealizedPnlMinor >= 0
                    ? '长高了 ${MoneyMath.formatMinor(holding.unrealizedPnlMinor, signed: true)}'
                    : '蹲一蹲 ${MoneyMath.formatMinor(holding.unrealizedPnlMinor)}',
                bg: const Color(0xC8FFFFFF),
                fg: holding.unrealizedPnlMinor >= 0 ? AppColors.growTeal : AppColors.growOrange,
              ),
              const SizedBox(width: 8),
              if (holding.dividendMinor > 0)
                StatusBadge(
                  text: '结果了 ${MoneyMath.formatMinor(holding.dividendMinor)}',
                  bg: AppColors.cashBg,
                  fg: AppColors.cashIcon,
                ),
              const Spacer(),
              Text(
                '占比 ${(sharePct * 100).round()}%',
                style: const TextStyle(fontSize: 12, color: AppColors.inkMuted, fontWeight: FontWeight.w500),
              ),
            ],
          ),
          const SizedBox(height: 10),
          GrowthProgressBar(progress: sharePct, height: 8),
        ],
      ),
    );
  }
}
