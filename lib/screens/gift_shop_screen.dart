import 'package:flutter/material.dart';
import '../data/ledger_repository.dart';
import '../models/ledger_models.dart';
import '../theme/app_theme.dart';
import '../widgets/warm_cards.dart';

/// 孩子端礼物商店：用积分或现金兑换礼物
class GiftShopScreen extends StatefulWidget {
  const GiftShopScreen({
    super.key,
    required this.repository,
    required this.overview,
    required this.onChanged,
  });

  final LedgerRepository repository;
  final ChildOverview overview;
  final Future<void> Function() onChanged;

  @override
  State<GiftShopScreen> createState() => _GiftShopScreenState();
}

class _GiftShopScreenState extends State<GiftShopScreen> {
  List<GiftItem> _gifts = [];
  List<GiftRedemptionItem> _history = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final gifts = await widget.repository.listGifts(activeOnly: true);
      final history = await widget.repository.listGiftRedemptions(
        childId: widget.overview.child.id,
        limit: 20,
      );
      if (!mounted) return;
      setState(() {
        _gifts = gifts;
        _history = history;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _redeem(GiftItem gift) async {
    // 方案 B：按礼物配置同时扣除积分与/或现金
    final deductLines = <String>[];
    if (gift.hasPointsOption) {
      deductLines.add('• ${gift.pointsCost} 积分（当前 ${widget.overview.pointsBalance}）');
    }
    if (gift.hasCashOption) {
      deductLines.add(
        '• ${MoneyMath.formatMinor(gift.cashMinorCost)}（当前约 ${MoneyMath.formatMinor(widget.overview.cashMinor)}）',
      );
    }

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${gift.emoji} ${gift.name}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (gift.description != null && gift.description!.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Text(
                  gift.description!,
                  style: const TextStyle(fontSize: 13.5, color: AppColors.inkMuted),
                ),
              ),
            const Text('确认兑换将扣除：', style: TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            for (final line in deductLines)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(line, style: const TextStyle(fontSize: 13.5)),
              ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('确认兑换')),
        ],
      ),
    );
    if (ok != true) return;

    try {
      await widget.repository.redeemGift(
        childId: widget.overview.child.id,
        giftId: gift.id,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('已兑换 ${gift.emoji} ${gift.name}（${gift.costLabel}）'),
        ),
      );
      await widget.onChanged();
      await _reload();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('兑换失败：$e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.outerBg,
      appBar: AppBar(
        title: Text('${widget.overview.child.name}的礼物商店'),
        backgroundColor: AppColors.outerBg,
        elevation: 0,
        foregroundColor: AppColors.inkSlate,
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Text(_error!))
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                  children: [
                    SoftCard(
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Color(0xFFFFF0E0), Color(0xFFFFE4C8)],
                      ),
                      borderColor: const Color(0x88FFFFFF),
                      child: Row(
                        children: [
                          const Text('🎁', style: TextStyle(fontSize: 28)),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text('按礼物标价扣除积分与/或现金', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                                const SizedBox(height: 4),
                                Text(
                                  '当前 ${widget.overview.pointsBalance} 积分 · 现金约 ${MoneyMath.formatMinor(widget.overview.cashMinor)}',
                                  style: const TextStyle(fontSize: 12.5, color: AppColors.inkMuted),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    const Text('可兑换礼物', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 8),
                    if (_gifts.isEmpty)
                      const SoftCard(child: Text('还没有上架礼物，请家长在代管台添加～')),
                    for (final g in _gifts) ...[
                      SoftCard(
                        radius: 20,
                        onTap: g.inStock ? () => _redeem(g) : null,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              width: 48,
                              height: 48,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: const Color(0xFFFFF3E0),
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Text(g.emoji, style: const TextStyle(fontSize: 24)),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(g.name, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700)),
                                      ),
                                      if (!g.inStock)
                                        const StatusBadge(text: '已兑完', bg: Color(0xFFECEFF4), fg: AppColors.inkMuted),
                                    ],
                                  ),
                                  if (g.description != null && g.description!.isNotEmpty) ...[
                                    const SizedBox(height: 3),
                                    Text(g.description!, style: const TextStyle(fontSize: 12.5, color: AppColors.inkMuted, height: 1.35)),
                                  ],
                                  const SizedBox(height: 6),
                                  Text(
                                    g.costLabel,
                                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.growTeal),
                                  ),
                                  if (!g.isUnlimited) ...[
                                    const SizedBox(height: 2),
                                    Text('剩余 ${g.stock} 件', style: const TextStyle(fontSize: 11.5, color: AppColors.inkMuted)),
                                  ],
                                ],
                              ),
                            ),
                            if (g.inStock)
                              const Icon(Icons.chevron_right_rounded, color: AppColors.inkMuted),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],
                    if (_history.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      const Text('最近兑换', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 8),
                      for (final h in _history) ...[
                        SoftCard(
                          radius: 16,
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          child: Row(
                            children: [
                              Text(h.giftEmoji, style: const TextStyle(fontSize: 20)),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(h.giftName, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                                    Text(
                                      h.redeemedAt.length >= 10 ? h.redeemedAt.substring(0, 10) : h.redeemedAt,
                                      style: const TextStyle(fontSize: 11.5, color: AppColors.inkMuted),
                                    ),
                                  ],
                                ),
                              ),
                              Text(h.payLabel, style: const TextStyle(fontSize: 12.5, color: AppColors.inkSlate)),
                            ],
                          ),
                        ),
                        const SizedBox(height: 8),
                      ],
                    ],
                  ],
                ),
    );
  }
}
