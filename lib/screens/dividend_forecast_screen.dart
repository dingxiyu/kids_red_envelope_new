import 'package:flutter/material.dart';
import '../models/ledger_models.dart';
import '../theme/app_theme.dart';
import '../widgets/warm_cards.dart';

/// 一年股息预测详情页（延续奶油暖色绘本质感，展示预计年分红、月均睡后零花与持仓拆解）
class DividendForecastScreen extends StatelessWidget {
  const DividendForecastScreen({super.key, required this.overview});

  final ChildOverview overview;

  @override
  Widget build(BuildContext context) {
    final annualMinor = overview.projectedAnnualDividendMinor;
    final monthlyMinor = overview.projectedMonthlyDividendMinor;
    final sortedHoldings = [...overview.holdings]
      ..sort((a, b) => b.projectedAnnualDividendMinor.compareTo(a.projectedAnnualDividendMinor));
    final hasAnyYield = sortedHoldings.any((h) => h.dividendYieldBps > 0);

    return Scaffold(
      backgroundColor: AppColors.outerBg,
      appBar: AppBar(
        title: Text('${overview.child.name}的一年股息预测'),
        backgroundColor: AppColors.outerBg,
        foregroundColor: AppColors.inkSlate,
        elevation: 0,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
        children: [
          // 暖绿 → 青绿柔和渐变主卡
          Container(
            width: double.infinity,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF1EB087), Color(0xFF0E8A6D)],
              ),
              borderRadius: BorderRadius.circular(26),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x360E8A6D),
                  blurRadius: 20,
                  offset: Offset(0, 8),
                ),
              ],
            ),
            child: Stack(
              children: [
                const Positioned(
                  top: -40,
                  right: -28,
                  child: GlowOrb(size: 160, color: Color(0x38FFFFFF)),
                ),
                const Positioned(
                  bottom: -52,
                  left: -24,
                  child: GlowOrb(size: 140, color: Color(0x28FFE09E)),
                ),
                Padding(
                  padding: const EdgeInsets.all(22),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            '🥚 预计一年可“下蛋”总额',
                            style: TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w600),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3.5),
                            decoration: BoxDecoration(
                              color: const Color(0x2EFFFFFF),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(color: const Color(0x45FFFFFF), width: 0.8),
                            ),
                            child: Text(
                              '按当前市值折算 CNY',
                              style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(
                        MoneyMath.formatMinor(annualMinor),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 36,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.8,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          _HeroPill(text: '平均每月约 ${MoneyMath.formatMinor(monthlyMinor)}'),
                          _HeroPill(text: MoneyMath.dividendLifeAnchor(annualMinor)),
                        ],
                      ),
                      const SizedBox(height: 10),
                      const Text(
                        '公式：单只市值 × 预计年股息率(%)，多币种已按最新汇率折合人民币。',
                        style: TextStyle(color: Color(0xD9FFFFFF), fontSize: 11.5),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          if (sortedHoldings.isEmpty || !hasAnyYield)
            SoftCard(
              radius: 22,
              padding: const EdgeInsets.all(22),
              child: Column(
                children: [
                  Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      color: AppColors.goalBg,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: const Icon(Icons.eco_rounded, size: 28, color: AppColors.growTeal),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    '还没给股票设置股息率哦',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.inkSlate),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    '请爸妈在家长代管台 →「买卖/分红/收盘价」或「新增股票/ETF」里设置预计年股息率（%），就能看到一年能下多少颗“金蛋”啦！',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 13, color: AppColors.inkMuted, height: 1.45),
                  ),
                ],
              ),
            ),
          if (sortedHoldings.isNotEmpty) ...[
            if (!hasAnyYield) const SizedBox(height: 14),
            const Padding(
              padding: EdgeInsets.only(left: 4, bottom: 10),
              child: Text(
                '持仓股息预测明细',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.inkSlate),
              ),
            ),
            for (final h in sortedHoldings) ...[
              _ForecastHoldingCard(holding: h, totalProjectedMinor: annualMinor),
              const SizedBox(height: 11),
            ],
          ],
        ],
      ),
    );
  }
}

class _HeroPill extends StatelessWidget {
  const _HeroPill({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0x30FFFFFF),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: const Color(0x45FFFFFF), width: 0.8),
      ),
      child: Text(
        text,
        style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
      ),
    );
  }
}

class _ForecastHoldingCard extends StatelessWidget {
  const _ForecastHoldingCard({
    required this.holding,
    required this.totalProjectedMinor,
  });

  final HoldingSnapshot holding;
  final int totalProjectedMinor;

  @override
  Widget build(BuildContext context) {
    final isEtf = holding.assetType == 'ETF';
    final hasYield = holding.dividendYieldBps > 0;
    final projected = holding.projectedAnnualDividendMinor;
    final ratio = totalProjectedMinor > 0 ? projected / totalProjectedMinor : 0.0;

    return SoftCard(
      radius: 20,
      color: AppColors.creamCard,
      padding: const EdgeInsets.all(15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  gradient: isEtf ? AppColors.etfIconGradient : AppColors.stockIconGradient,
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(
                  isEtf ? Icons.shopping_basket_rounded : Icons.park_rounded,
                  color: Colors.white,
                  size: 18,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      holding.displayLabel,
                      style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: AppColors.inkSlate),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '当前市值 ${MoneyMath.formatMinor(holding.marketValueMinor)}',
                      style: const TextStyle(fontSize: 11.5, color: AppColors.inkMuted),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    hasYield ? MoneyMath.formatMinor(projected) : '¥0.00',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: hasYield ? AppColors.growTeal : AppColors.inkMuted,
                    ),
                  ),
                  const SizedBox(height: 2),
                  StatusBadge(
                    text: hasYield ? '股息率 ${MoneyMath.formatYieldBps(holding.dividendYieldBps)}' : '暂未设置股息',
                    bg: hasYield ? AppColors.goalBg : AppColors.softTrack,
                    fg: hasYield ? AppColors.growTeal : AppColors.inkMuted,
                  ),
                ],
              ),
            ],
          ),
          if (hasYield) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: GrowthProgressBar(
                    progress: ratio,
                    height: 8,
                    gradient: AppColors.assetGoalGradient,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '占预测 ${(ratio * 100).round()}%',
                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.inkMuted),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
