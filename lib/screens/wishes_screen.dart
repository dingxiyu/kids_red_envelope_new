import 'package:flutter/material.dart';
import '../data/ledger_repository.dart';
import '../models/ledger_models.dart';
import '../theme/app_theme.dart';
import '../widgets/warm_cards.dart';
import 'gift_shop_screen.dart';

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
      goalKind: result.goalKind,
      targetMinor: result.targetMinor,
      savedMinor: result.savedMinor,
    );
    if (!context.mounted) return;
    await onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final daysLeft = overview.child.daysUntilHandover();
    final year = DateTime.now().year;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 108),
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('${overview.child.name}的心愿罐', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            TextButton.icon(
              onPressed: () => _showAddGoalDialog(context),
              icon: const Icon(Icons.add_rounded, size: 18, color: AppColors.growTeal),
              label: const Text('新增心愿', style: TextStyle(color: AppColors.growTeal, fontWeight: FontWeight.w600)),
            ),
          ],
        ),
        const SizedBox(height: 8),
        SoftCard(
          onTap: () {
            Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => GiftShopScreen(
                  repository: repository,
                  overview: overview,
                  onChanged: onChanged,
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
          radius: 18,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: const Row(
            children: [
              Text('🎁', style: TextStyle(fontSize: 22)),
              SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('礼物商店', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700)),
                    SizedBox(height: 2),
                    Text('积分 + 现金组合兑换礼物', style: TextStyle(fontSize: 12, color: AppColors.inkMuted)),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: AppColors.inkMuted, size: 20),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (overview.goals.isEmpty)
          const SoftCard(child: Text('还没有心愿罐，点右上角“新增心愿”开始吧。')),
        for (final g in overview.goals) ...[
          SoftCard(
            color: g.isAssetGoal ? AppColors.etfBg : AppColors.goalBg,
            borderColor: const Color(0x88FFFFFF),
            radius: 24,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        gradient: g.isAssetGoal ? AppColors.etfIconGradient : const LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [Color(0xFF6DD5B0), Color(0xFF24A184)],
                        ),
                        borderRadius: BorderRadius.circular(12),
                        boxShadow: const [
                          BoxShadow(color: Color(0x142B3A55), blurRadius: 8, offset: Offset(0, 3)),
                        ],
                      ),
                      child: Icon(
                        g.isAssetGoal ? Icons.trending_up_rounded : Icons.favorite_rounded,
                        size: 19,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(g.title, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700)),
                          const SizedBox(height: 3),
                          StatusBadge(
                            text: g.isAssetGoal ? '🌱 会生钱（资产）' : '🎁 纯消耗（消费）',
                            bg: const Color(0xD8FFFFFF),
                            fg: g.isAssetGoal ? AppColors.etfIcon : AppColors.growTeal,
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: const Color(0xDCFFFFFF),
                        borderRadius: BorderRadius.circular(999),
                        boxShadow: const [
                          BoxShadow(color: Color(0x0D2B3A55), blurRadius: 6, offset: Offset(0, 2)),
                        ],
                      ),
                      child: Text(
                        '${(g.progress * 100).round()}%',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: g.isAssetGoal ? AppColors.etfIcon : AppColors.growTeal,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 11),
                Text(
                  '已攒 ${MoneyMath.formatMinor(g.savedMinor)} / 目标 ${MoneyMath.formatMinor(g.targetMinor)}',
                  style: const TextStyle(fontSize: 12.8, color: AppColors.inkMuted, fontWeight: FontWeight.w500),
                ),
                const SizedBox(height: 8),
                GrowthProgressBar(
                  progress: g.progress,
                  height: 10,
                  trackColor: const Color(0x99FFFFFF),
                  gradient: g.isAssetGoal ? AppColors.assetGoalGradient : AppColors.progressGradient,
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        SoftCard(
          radius: 22,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('财商勋章墙', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _badge('🏅 第一笔压岁钱', AppColors.cashBg),
                  if (overview.totalDividendMinor > 0) _badge('🍎 小果农 · 首次结果', AppColors.etfBg),
                  if (overview.liabilitiesMinor == 0) _badge('✨ 零负债小达人', AppColors.goalBg),
                  _badge('🛡️ 账本确权小卫士', AppColors.macaronLavender),
                  if (daysLeft != null) _badge('🎂 18岁约定 $daysLeft天', AppColors.stockBg),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        PointsStarCard(
          pointsBalance: overview.pointsBalance,
          pointsRateMinor: overview.pointsRateMinor,
          recentPoints: overview.recentPoints,
          maxItems: 5,
        ),
        const SizedBox(height: 12),
        // 年度小股东年报：柔和马卡龙四格数据卡
        SoftCard(
          color: AppColors.creamCard,
          radius: 24,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('📘 $year 年度小股东年报', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.inkSlate)),
                  StatusBadge(
                    text: '${overview.child.avatarEmoji} ${overview.child.name}',
                    bg: AppColors.cashBg,
                    fg: AppColors.cashIcon,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: _reportCell(
                      '🧧 收到压岁钱',
                      MoneyMath.formatMinor(overview.yearRedEnvelopeMinor),
                      AppColors.macaronPeach,
                      AppColors.cashIcon,
                    ),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: _reportCell(
                      '🍎 睡后分红(结果了)',
                      MoneyMath.formatMinor(overview.yearDividendMinor),
                      AppColors.macaronMint,
                      AppColors.growTeal,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 9),
              Row(
                children: [
                  Expanded(
                    child: _reportCell(
                      '🧾 已还清借条',
                      '${overview.paidOffLiabilitiesCount} 张',
                      AppColors.macaronLavender,
                      const Color(0xFF6B52A8),
                    ),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: _reportCell(
                      '💎 当前净资产',
                      MoneyMath.formatMinor(overview.netAssetsMinor),
                      AppColors.macaronSky,
                      AppColors.etfIcon,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 11),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                decoration: BoxDecoration(
                  color: AppColors.cashBg,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(
                  overview.yearDividendMinor > 0
                      ? '今年的睡后分红${MoneyMath.dividendLifeAnchor(overview.yearDividendMinor)}，好公司正在悄悄替你打工！'
                      : '把压岁钱稳稳放进会生钱的篮子里，明年就能收获第一批小果实啦。',
                  style: const TextStyle(fontSize: 12.5, height: 1.45, color: AppColors.inkSlate),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _reportCell(String label, String value, Color bg, Color accent) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0x88FFFFFF)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: accent)),
            const SizedBox(height: 4),
            Text(
              value,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.inkSlate, letterSpacing: -0.2),
            ),
          ],
        ),
      );

  Widget _badge(String text, Color bg) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: const Color(0x88FFFFFF)),
        ),
        child: Text(text, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
      );
}

class _AddGoalResult {
  const _AddGoalResult({
    required this.title,
    required this.goalKind,
    required this.targetMinor,
    required this.savedMinor,
  });

  final String title;
  final String goalKind;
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
  String _goalKind = 'CONSUMPTION';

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
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'ASSET', label: Text('会生钱')),
                ButtonSegment(value: 'CONSUMPTION', label: Text('纯消耗')),
              ],
              selected: {_goalKind},
              onSelectionChanged: (s) => setState(() => _goalKind = s.first),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _titleCtrl,
              decoration: InputDecoration(
                hintText: _goalKind == 'ASSET' ? '如：再攒 100 份沪深300ETF' : '如：滑板车 / 自行车',
              ),
            ),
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
                goalKind: _goalKind,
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
