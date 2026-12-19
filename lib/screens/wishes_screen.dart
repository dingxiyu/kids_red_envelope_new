import 'package:flutter/material.dart';
import '../data/ledger_repository.dart';
import '../models/ledger_models.dart';
import '../theme/app_theme.dart';
import '../widgets/warm_cards.dart';

class WishesScreen extends StatelessWidget {
  const WishesScreen({
    super.key,
    required this.repository,
    required this.overview,
    required this.onChanged,
  });

  final LedgerRepository repository;
  final ChildOverview overview;
  final Future<void> Function() onChanged;

  Future<void> _showAddGoalDialog(BuildContext context) async {
    final titleCtrl = TextEditingController();
    final targetCtrl = TextEditingController();
    final savedCtrl = TextEditingController(text: '0');

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.creamCard,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: Text('给${overview.child.name}添个心愿罐'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: titleCtrl, decoration: const InputDecoration(hintText: '心愿名称，如：滑板车')),
            const SizedBox(height: 10),
            TextField(
              controller: targetCtrl,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(hintText: '目标金额（元）'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: savedCtrl,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(hintText: '已攒金额（元）'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.growTeal),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('种下心愿'),
          ),
        ],
      ),
    );

    if (ok == true) {
      final target = MoneyMath.parseMajorToMinor(targetCtrl.text);
      final saved = MoneyMath.parseMajorToMinor(savedCtrl.text) ?? 0;
      if (titleCtrl.text.trim().isNotEmpty && target != null && target > 0) {
        await repository.addGoal(
          childId: overview.child.id,
          title: titleCtrl.text.trim(),
          targetMinor: target,
          savedMinor: saved < 0 ? 0 : saved,
        );
        await onChanged();
      }
    }
    titleCtrl.dispose();
    targetCtrl.dispose();
    savedCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final daysLeft = overview.child.daysUntilHandover();

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('${overview.child.name}的心愿罐', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
            TextButton.icon(
              onPressed: () => _showAddGoalDialog(context),
              icon: const Icon(Icons.add_rounded, size: 18, color: AppColors.growTeal),
              label: const Text('新增心愿', style: TextStyle(color: AppColors.growTeal, fontWeight: FontWeight.w600)),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (overview.goals.isEmpty)
          const SoftCard(child: Text('还没有心愿罐，点右上角“新增心愿”开始吧。')),
        for (final g in overview.goals) ...[
          SoftCard(
            color: AppColors.goalBg,
            radius: 24,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: const Color(0xC8FFFFFF),
                        borderRadius: BorderRadius.circular(11),
                      ),
                      child: const Icon(Icons.favorite_rounded, size: 18, color: AppColors.goalIcon),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(g.title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                    ),
                    Text(
                      '${(g.progress * 100).round()}%',
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.growTeal),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  '已攒 ${MoneyMath.formatMinor(g.savedMinor)} / 目标 ${MoneyMath.formatMinor(g.targetMinor)}',
                  style: const TextStyle(fontSize: 13, color: AppColors.inkMuted),
                ),
                const SizedBox(height: 8),
                GrowthProgressBar(progress: g.progress, height: 9),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        SoftCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('财商勋章墙', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _badge('🏅 第一笔压岁钱', AppColors.cashBg),
                  if (overview.totalDividendMinor > 0) _badge('🍎 小果农 · 首次结果', AppColors.etfBg),
                  _badge('🛡️ 账本确权小卫士', AppColors.goalBg),
                  if (daysLeft != null) _badge('🎂 18岁约定 $daysLeft天', AppColors.stockBg),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        SoftCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('年度账本故事', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              Text(
                '2026 年，${overview.child.name}已经把长辈的祝福稳稳存进小金库：'
                '现金口袋里有 ${MoneyMath.formatMinor(overview.cashMinor)}，'
                '投资花园里还种着 ${MoneyMath.formatMinor(overview.stockMinor + overview.etfMinor)} 的名义持仓，'
                '今年一共结出 ${MoneyMath.formatMinor(overview.totalDividendMinor)} 的果实。',
                style: const TextStyle(fontSize: 14, height: 1.55, color: AppColors.inkSlate),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _badge(String text, Color bg) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
        child: Text(text, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
      );
}
