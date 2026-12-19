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
    final result = await showDialog<_AddGoalResult>(
      context: context,
      builder: (_) => _AddGoalDialog(childName: overview.child.name),
    );
    if (result == null || !context.mounted) return;

    await repository.addGoal(
      childId: overview.child.id,
      title: result.title,
      targetMinor: result.targetMinor,
      savedMinor: result.savedMinor,
    );
    if (!context.mounted) return;
    await onChanged();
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

class _AddGoalResult {
  const _AddGoalResult({
    required this.title,
    required this.targetMinor,
    required this.savedMinor,
  });

  final String title;
  final int targetMinor;
  final int savedMinor;
}

class _AddGoalDialog extends StatefulWidget {
  const _AddGoalDialog({required this.childName});

  final String childName;

  @override
  State<_AddGoalDialog> createState() => _AddGoalDialogState();
}

class _AddGoalDialogState extends State<_AddGoalDialog> {
  final _titleCtrl = TextEditingController();
  final _targetCtrl = TextEditingController();
  final _savedCtrl = TextEditingController(text: '0');

  @override
  void dispose() {
    _titleCtrl.dispose();
    _targetCtrl.dispose();
    _savedCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppColors.creamCard,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      title: Text('给${widget.childName}添个心愿罐'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(controller: _titleCtrl, decoration: const InputDecoration(hintText: '心愿名称，如：滑板车')),
          const SizedBox(height: 10),
          TextField(
            controller: _targetCtrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(hintText: '目标金额（元）'),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _savedCtrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(hintText: '已攒金额（元）'),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('取消')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppColors.growTeal),
          onPressed: () {
            final title = _titleCtrl.text.trim();
            final target = MoneyMath.parseMajorToMinor(_targetCtrl.text);
            final saved = MoneyMath.parseMajorToMinor(_savedCtrl.text) ?? 0;
            if (title.isEmpty || target == null || target <= 0) {
              Navigator.of(context).pop();
              return;
            }
            Navigator.of(context).pop(
              _AddGoalResult(
                title: title,
                targetMinor: target,
                savedMinor: saved < 0 ? 0 : saved,
              ),
            );
          },
          child: const Text('种下心愿'),
        ),
      ],
    );
  }
}
