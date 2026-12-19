import 'package:flutter/material.dart';
import '../models/ledger_models.dart';
import '../theme/app_theme.dart';
import '../widgets/warm_cards.dart';
import 'dividend_forecast_screen.dart';

class GardenScreen extends StatelessWidget {
  const GardenScreen({super.key, required this.overview});

  final ChildOverview overview;

  @override
  Widget build(BuildContext context) {
    final investTotal = overview.stockMinor + overview.etfMinor;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 108),
      children: [
        // 顶部柔和代持横幅
        SoftCard(
          gradient: AppColors.custodyBannerGradient,
          borderColor: const Color(0x99FFFFFF),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: const Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.verified_user_rounded, size: 19, color: AppColors.growTeal),
              SizedBox(width: 9),
              Expanded(
                child: Text(
                  '小股东花园：每份股票/ETF 都是陪好公司一起长大；每 50 元分红约够买 1 本绘本，每 10 元约够 1 个冰淇淋。',
                  style: TextStyle(fontSize: 12.8, color: AppColors.inkSlate, height: 1.42),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        SoftCard(
          radius: 22,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${overview.child.name}的投资花园', style: const TextStyle(fontSize: 13, color: AppColors.inkMuted, fontWeight: FontWeight.w500)),
                  const SizedBox(height: 5),
                  Text(
                    MoneyMath.formatMinor(investTotal),
                    style: const TextStyle(
                      fontSize: 27,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.5,
                      color: AppColors.inkSlate,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: AppColors.cashBg,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '🥚 累计下蛋：${MoneyMath.dividendLifeAnchor(overview.totalDividendMinor)}',
                      style: const TextStyle(fontSize: 11.2, color: AppColors.cashIcon, fontWeight: FontWeight.w600),
                    ),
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
                        : '蹲一蹲 ${MoneyMath.formatMinor(overview.totalGrowthMinor)}',
                    bg: AppColors.goalBg,
                    fg: AppColors.growTeal,
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        SoftCard(
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFFE6F8F1), Color(0xFFE7F3FF)],
          ),
          borderColor: const Color(0xAAFFFFFF),
          radius: 20,
          onTap: () {
            Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => DividendForecastScreen(overview: overview),
              ),
            );
          },
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  gradient: AppColors.assetGoalGradient,
                  borderRadius: BorderRadius.circular(13),
                ),
                child: const Icon(Icons.auto_graph_rounded, color: Colors.white, size: 21),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '一年股息预测',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.inkSlate),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      overview.projectedAnnualDividendMinor > 0
                          ? '预计可下蛋 ${MoneyMath.formatMinor(overview.projectedAnnualDividendMinor)}（月均 ${MoneyMath.formatMinor(overview.projectedMonthlyDividendMinor)}）'
                          : '默认 0% 无股息 · 点这里查看预测与设置引导',
                      style: const TextStyle(fontSize: 11.8, color: AppColors.inkMuted),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.arrow_forward_ios_rounded, size: 15, color: AppColors.growTeal),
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
    final iconGrad = isEtf ? AppColors.etfIconGradient : AppColors.stockIconGradient;
    final sharePct = investTotal > 0 ? holding.marketValueMinor / investTotal : 0.0;

    return SoftCard(
      color: bg,
      borderColor: const Color(0x88FFFFFF),
      radius: 22,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  gradient: iconGrad,
                  borderRadius: BorderRadius.circular(13),
                  boxShadow: const [
                    BoxShadow(color: Color(0x162B3A55), blurRadius: 8, offset: Offset(0, 3)),
                  ],
                ),
                child: Icon(
                  isEtf ? Icons.shopping_basket_rounded : Icons.park_rounded,
                  color: Colors.white,
                  size: 21,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                          decoration: BoxDecoration(
                            color: const Color(0xD8FFFFFF),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            holding.symbol,
                            style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: iconColor, letterSpacing: 0.2),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            holding.name,
                            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.inkSlate),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${isEtf ? 'ETF' : '股票'} · ${holding.market} · ${MoneyMath.formatShares(holding.netQtyScaled)} 份 · 现价 ${holding.currency} ${MoneyMath.formatPrice(holding.closePriceScaled)}',
                      style: const TextStyle(fontSize: 11.5, color: AppColors.inkMuted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    MoneyMath.formatMinor(holding.marketValueMinor),
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, letterSpacing: -0.3),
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
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xC8FFFFFF),
                borderRadius: BorderRadius.circular(13),
                border: Border.all(color: const Color(0xAAFFFFFF)),
              ),
              child: Text(
                '💡 ${holding.thesisNote!.trim()}',
                style: const TextStyle(fontSize: 12.5, color: AppColors.inkSlate, height: 1.38),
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
                bg: const Color(0xD8FFFFFF),
                fg: holding.unrealizedPnlMinor >= 0 ? AppColors.growTeal : AppColors.growOrange,
              ),
              StatusBadge(
                text: '🗓️ 已陪伴 ${holding.daysHeld} 天',
                bg: const Color(0xD8FFFFFF),
                fg: AppColors.inkSlate,
              ),
              if (holding.dividendMinor > 0)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
                  decoration: BoxDecoration(
                    color: AppColors.cashBg,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: const Color(0x99FFFFFF)),
                  ),
                  child: Text(
                    '🥚 ${MoneyMath.formatMinor(holding.dividendMinor)} · ${holding.dividendAnchorText}',
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.cashIcon),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: GrowthProgressBar(
                  progress: sharePct,
                  height: 9,
                  trackColor: const Color(0x88FFFFFF),
                  gradient: isEtf ? AppColors.assetGoalGradient : AppColors.progressGradient,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '占比 ${(sharePct * 100).round()}%',
                style: const TextStyle(fontSize: 11.5, color: AppColors.inkMuted, fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
