import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../data/ledger_repository.dart';
import '../models/ledger_models.dart';
import '../theme/app_theme.dart';
import '../widgets/parent_gate.dart';
import '../widgets/warm_cards.dart';

class ParentDeskScreen extends StatefulWidget {
  const ParentDeskScreen({
    super.key,
    required this.repository,
    required this.familyOverview,
    required this.onChanged,
    required this.onAddChild,
  });

  final LedgerRepository repository;
  final FamilyOverview familyOverview;
  final Future<void> Function() onChanged;
  final VoidCallback onAddChild;

  @override
  State<ParentDeskScreen> createState() => _ParentDeskScreenState();
}

class _ParentDeskScreenState extends State<ParentDeskScreen> {
  int? _filterChildId;
  List<LedgerTxItem> _pending = const [];
  List<LedgerTxItem> _confirmed = const [];
  bool _loading = true;
  bool _busyBackup = false;

  @override
  void initState() {
    super.initState();
    _loadLists();
  }

  @override
  void didUpdateWidget(covariant ParentDeskScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final validIds = widget.familyOverview.childrenOverviews.map((e) => e.child.id).toSet();
    if (_filterChildId != null && !validIds.contains(_filterChildId)) {
      _filterChildId = null;
    }
    _loadLists();
  }

  Future<void> _loadLists() async {
    final pending = await widget.repository.getPending(childId: _filterChildId);
    final confirmed = await widget.repository.getConfirmedTransactions(childId: _filterChildId, limit: 25);
    if (!mounted) return;
    setState(() {
      _pending = pending;
      _confirmed = confirmed;
      _loading = false;
    });
  }

  Future<void> _review(LedgerTxItem tx, bool approve) async {
    await widget.repository.reviewTransaction(txId: tx.id, approve: approve, operatorName: '家长');
    if (!mounted) return;
    await widget.onChanged();
    if (!mounted) return;
    await _loadLists();
  }

  Future<void> _reverse(LedgerTxItem tx) async {
    final reason = await showDialog<String>(
      context: context,
      builder: (_) => _ReverseTxDialog(tx: tx),
    );
    if (reason == null || !mounted) return;

    try {
      await widget.repository.reverseTransaction(originalTxId: tx.id, reason: reason, operatorName: '家长');
      if (!mounted) return;
      await widget.onChanged();
      if (!mounted) return;
      await _loadLists();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('冲正失败：$e')));
    }
  }

  Future<void> _confirmDeleteChild() async {
    final children = widget.familyOverview.childrenOverviews.map((e) => e.child).toList();
    if (children.isEmpty) return;

    final targetId = await showDialog<int>(
      context: context,
      builder: (_) => _DeleteChildDialog(
        children: children,
        initialChildId: _filterChildId ?? children.first.id,
      ),
    );
    if (targetId == null || !mounted) return;

    final deletedName = children.firstWhere((c) => c.id == targetId, orElse: () => children.first).name;
    try {
      await widget.repository.deleteChild(targetId);
      if (!mounted) return;
      if (_filterChildId == targetId) {
        setState(() => _filterChildId = null);
      }
      await widget.onChanged();
      if (!mounted) return;
      await _loadLists();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已删除孩子「$deletedName」')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('删除孩子失败：$e')),
      );
    }
  }

  Future<void> _showAddLiabilityDialog() async {
    final children = widget.familyOverview.childrenOverviews.map((e) => e.child).toList();
    if (children.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('请先添加孩子账号')));
      return;
    }
    final res = await showDialog<_AddLiabilityResult>(
      context: context,
      builder: (_) => _AddLiabilityDialog(
        children: children,
        initialChildId: _filterChildId ?? children.first.id,
      ),
    );
    if (res == null || !mounted) return;
    try {
      await widget.repository.addLiability(
        childId: res.childId,
        title: res.title,
        principalMinor: res.principalMinor,
        note: res.note,
      );
      if (!mounted) return;
      await widget.onChanged();
      if (!mounted) return;
      await _loadLists();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('已记小借条：${res.title}')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('记借条失败：$e')));
    }
  }

  Future<void> _showRepayDialog(LiabilityItem item, String childName) async {
    final res = await showDialog<_RepayLiabilityResult>(
      context: context,
      builder: (_) => _RepayLiabilityDialog(item: item, childName: childName),
    );
    if (res == null || !mounted) return;
    try {
      await widget.repository.repayLiability(
        liabilityId: item.id,
        repayMinor: res.repayMinor,
        deductCash: res.deductCash,
      );
      if (!mounted) return;
      await widget.onChanged();
      if (!mounted) return;
      await _loadLists();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已记录还款 ${MoneyMath.formatMinor(res.repayMinor)}${res.deductCash ? '（已从现金扣除）' : '（仅标记已还）'}')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('还款失败：$e')));
    }
  }

  Future<void> _showSavingsMatchDialog() async {
    final children = widget.familyOverview.childrenOverviews.map((e) => e.child).toList();
    if (children.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('请先添加孩子账号')));
      return;
    }
    final res = await showDialog<_SavingsMatchResult>(
      context: context,
      builder: (_) => _SavingsMatchDialog(
        children: children,
        initialChildId: _filterChildId ?? children.first.id,
      ),
    );
    if (res == null || !mounted) return;
    try {
      await widget.repository.recordSavingsMatch(
        childId: res.childId,
        amountMinor: res.amountMinor,
        note: res.note,
      );
      if (!mounted) return;
      await widget.onChanged();
      if (!mounted) return;
      await _loadLists();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已发放储蓄匹配金 ${MoneyMath.formatMinor(res.amountMinor)}')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('发放失败：$e')));
    }
  }

  Future<void> _showFxSettingsDialog() async {
    final res = await showDialog<_FxSettingsResult>(
      context: context,
      builder: (_) => _FxSettingsDialog(currentRates: widget.familyOverview.fxRates),
    );
    if (res == null || !mounted) return;
    try {
      await widget.repository.upsertFxRate(baseCurrency: 'HKD', rateScaled: res.hkdRateScaled);
      await widget.repository.upsertFxRate(baseCurrency: 'USD', rateScaled: res.usdRateScaled);
      if (!mounted) return;
      await widget.onChanged();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('已更新汇率，净资产已重新折算')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('更新汇率失败：$e')));
    }
  }

  Future<void> _showPointsRateDialog() async {
    final newRateMinor = await showDialog<int>(
      context: context,
      builder: (_) => _PointsRateDialog(currentRateMinor: widget.familyOverview.pointsRateMinor),
    );
    if (newRateMinor == null || !mounted) return;
    try {
      await widget.repository.setPointsRateMinor(newRateMinor);
      if (!mounted) return;
      await widget.onChanged();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已更新兑换比例：1 积分 = ${MoneyMath.formatMinor(newRateMinor)}')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('设置比例失败：$e')));
    }
  }

  Future<void> _showAddPointsDialog() async {
    final children = widget.familyOverview.childrenOverviews.map((e) => e.child).toList();
    if (children.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('请先添加孩子账号')));
      return;
    }
    final res = await showDialog<_AddPointsResult>(
      context: context,
      builder: (_) => _AddPointsDialog(
        children: children,
        initialChildId: _filterChildId ?? children.first.id,
      ),
    );
    if (res == null || !mounted) return;
    try {
      await widget.repository.addRewardPoints(
        childId: res.childId,
        points: res.points,
        category: res.category,
        note: res.note,
      );
      if (!mounted) return;
      await widget.onChanged();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已发放 +${res.points} 积分（${PointsLedgerItem.categoryLabelOf(res.category)}）')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('发放积分失败：$e')));
    }
  }

  Future<void> _showPenaltyPointsDialog() async {
    final overviews = widget.familyOverview.childrenOverviews;
    if (overviews.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('请先添加孩子账号')));
      return;
    }
    final res = await showDialog<_PenaltyPointsResult>(
      context: context,
      builder: (_) => _PenaltyPointsDialog(
        overviews: overviews,
        initialChildId: _filterChildId ?? overviews.first.child.id,
      ),
    );
    if (res == null || !mounted) return;
    try {
      await widget.repository.deductPenaltyPoints(
        childId: res.childId,
        points: res.points,
        reasonTag: res.reasonTag,
        note: res.note,
      );
      if (!mounted) return;
      await widget.onChanged();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已记录约定扣分 -${res.points} 积分（${res.reasonTag}）')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('扣分失败：$e')));
    }
  }

  Future<void> _showRedeemPointsDialog() async {
    final overviews = widget.familyOverview.childrenOverviews;
    if (overviews.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('请先添加孩子账号')));
      return;
    }
    final accountsByChild = <int, List<AccountInfo>>{};
    for (final ov in overviews) {
      final accts = await widget.repository.listAccounts(ov.child.id);
      accountsByChild[ov.child.id] = accts
          .where((a) => a.accountType == 'CASH_POCKET' || a.accountType == 'BANK_DEMAND')
          .toList();
    }
    if (!mounted) return;
    final res = await showDialog<_RedeemPointsResult>(
      context: context,
      builder: (_) => _RedeemPointsDialog(
        overviews: overviews,
        accountsByChild: accountsByChild,
        pointsRateMinor: widget.familyOverview.pointsRateMinor,
        initialChildId: _filterChildId ?? overviews.first.child.id,
      ),
    );
    if (res == null || !mounted) return;
    try {
      final cashMinor = await widget.repository.redeemPointsToCash(
        childId: res.childId,
        points: res.points,
        accountId: res.accountId,
        note: res.note,
      );
      if (!mounted) return;
      await widget.onChanged();
      if (!mounted) return;
      await _loadLists();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已兑换 ${res.points} 积分 → 入账 ${MoneyMath.formatMinor(cashMinor)}')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('兑换失败：$e')));
    }
  }

  Future<void> _showGiftManageSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _GiftManageSheet(
        repository: widget.repository,
        onChanged: widget.onChanged,
      ),
    );
    if (mounted) await widget.onChanged();
  }

  Future<void> _changeParentPassword() async {
    final ok = await ParentGate.changePasswordDialog(context);
    if (ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('家长密码已更新')),
      );
    }
  }

  Future<void> _exportBackup() async {
    if (_busyBackup) return;
    setState(() => _busyBackup = true);
    try {
      final jsonStr = await widget.repository.exportBackupJson();
      final now = DateTime.now();
      final dateTag =
          '${now.year.toString().padLeft(4, '0')}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}';
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/xiaojinku_backup_$dateTag.json');
      await file.writeAsString(jsonStr, encoding: utf8);

      await Share.shareXFiles(
        [XFile(file.path, mimeType: 'application/json')],
        subject: '压岁钱小金库备份 ($dateTag)',
        text: '压岁钱小金库本地账本备份文件，换手机后可在「家长代管台 → 导入备份」中一键恢复。',
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('导出备份失败：$e')),
      );
    } finally {
      if (mounted) setState(() => _busyBackup = false);
    }
  }

  Future<void> _importBackup() async {
    if (_busyBackup) return;
    setState(() => _busyBackup = true);
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['json'],
        withData: true,
      );
      if (result == null || result.files.isEmpty) return;

      final picked = result.files.single;
      String rawJson;
      if (picked.bytes != null) {
        rawJson = utf8.decode(picked.bytes!);
      } else if (picked.path != null) {
        rawJson = await File(picked.path!).readAsString(encoding: utf8);
      } else {
        throw const FormatException('无法读取所选文件内容');
      }

      final preview = widget.repository.parseBackupJson(rawJson);
      if (!mounted) return;

      final exportedText = preview.exportedAt.isEmpty
          ? '未知时间'
          : preview.exportedAt.replaceFirst('T', ' ').split('.').first;

      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          backgroundColor: AppColors.creamCard,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          title: const Text('确认覆盖恢复备份？'),
          content: Text(
            '备份时间：$exportedText（v${preview.schemaVersion}）\n'
            '包含数据：\n'
            '• 孩子账号：${preview.childrenCount} 个\n'
            '• 账务流水：${preview.txCount} 条\n'
            '• 现金/股票/ETF 标的：${preview.assetCount} 个\n'
            '• 心愿目标：${preview.goalCount} 个\n'
            '• 小借条：${preview.liabilityCount} 张\n\n'
            '恢复将覆盖当前手机上的全部本地数据，兼容导入旧版 9 表备份，并自动重建防硬删双触发器。',
            style: const TextStyle(fontSize: 14, height: 1.5, color: AppColors.inkSlate),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('取消')),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: AppColors.parentSlate),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('确认恢复'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;

      await widget.repository.importBackupJson(rawJson);
      if (!mounted) return;
      setState(() => _filterChildId = null);
      await widget.onChanged();
      if (!mounted) return;
      await _loadLists();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('备份恢复成功：${preview.childrenCount} 个孩子，${preview.txCount} 条流水'),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('导入备份失败：$e')),
      );
    } finally {
      if (mounted) setState(() => _busyBackup = false);
    }
  }

  Future<void> _confirmClearDemoData() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppColors.creamCard,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: const Text('清空演示数据？'),
        content: const Text(
          '此操作会清空所有示例孩子账号、账户、流水、持仓、估值、心愿与小借条记录，仅保留基础亲友标签和人民币（CNY）现金字典。\n\n清空后无法恢复，但防硬删双触发器会自动重建，继续保护后续真实账本。',
          style: TextStyle(fontSize: 14, height: 1.5, color: AppColors.inkSlate),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('取消')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFC52824)),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('确认清空'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    try {
      await widget.repository.clearDemoData();
      if (!mounted) return;
      setState(() => _filterChildId = null);
      await widget.onChanged();
      if (!mounted) return;
      await _loadLists();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已清空演示数据，可点击「添加孩子」开始真实记账')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('清空演示数据失败：$e')),
      );
    }
  }

  Future<void> _showAddAssetDialog() async {
    final children = widget.familyOverview.childrenOverviews.map((e) => e.child).toList();
    final templates = await widget.repository.getSavedStockTemplates();
    if (!mounted) return;
    final result = await showDialog<_AddAssetResult>(
      context: context,
      builder: (_) => _AddAssetDialog(
        children: children,
        templates: templates,
        initialChildId: children.isNotEmpty ? (_filterChildId ?? children.first.id) : null,
      ),
    );
    if (result == null || !mounted) return;

    await widget.repository.addAssetWithOptionalPosition(
      symbol: result.symbol,
      name: result.name,
      assetType: result.assetType,
      market: result.market,
      currency: result.currency,
      thesisNote: result.thesisNote,
      dividendYieldBps: result.dividendYieldBps,
      childId: result.childId,
      qtyScaled: result.qtyScaled,
      costPriceScaled: result.costPriceScaled,
      currentPriceScaled: result.currentPriceScaled,
      feeMinor: result.feeMinor,
      deductCash: result.deductCash,
    );
    if (!mounted) return;
    await widget.onChanged();
    if (!mounted) return;
    await _loadLists();
    if (!mounted) return;
    final posText = (result.childId != null && result.qtyScaled != null && result.qtyScaled! > 0)
        ? (result.deductCash ? '（已记录持仓并扣减现金）' : '（已记录期初/赠与持仓，未扣现金）')
        : '';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('已添加标的：${result.symbol} · ${result.name}$posText')),
    );
  }

  /// 修正误选的股票 / ETF 类型（不影响持仓与流水，只改分类展示）
  Future<void> _showFixAssetTypeDialog() async {
    final assets = await widget.repository.listTradableAssets();
    if (!mounted) return;
    if (assets.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('还没有股票/ETF 标的，请先「新增股票/ETF」')),
      );
      return;
    }

    final result = await showDialog<_FixAssetTypeResult>(
      context: context,
      builder: (_) => _FixAssetTypeDialog(assets: assets),
    );
    if (result == null || !mounted) return;

    try {
      await widget.repository.updateAssetType(
        assetId: result.assetId,
        assetType: result.newType,
      );
      if (!mounted) return;
      await widget.onChanged();
      if (!mounted) return;
      await _loadLists();
      if (!mounted) return;
      final label = result.newType == 'ETF' ? 'ETF' : '股票';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已将 ${result.symbol} 修正为$label')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('修正失败：$e')));
    }
  }

  Future<void> _showTradeOrPriceDialog() async {
    final assets = await widget.repository.listTradableAssets();
    final children = widget.familyOverview.childrenOverviews.map((e) => e.child).toList();
    if (!mounted) return;
    if (children.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('请先添加孩子账号')));
      return;
    }
    if (assets.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('请先点击「新增股票/ETF」添加标的')));
      return;
    }

    final result = await showDialog<_TradeOrPriceResult>(
      context: context,
      builder: (_) => _TradeOrPriceDialog(
        assets: assets,
        children: children,
        initialChildId: _filterChildId ?? children.first.id,
      ),
    );
    if (result == null || !mounted) return;

    final asset = assets.firstWhere((a) => a.id == result.assetId);
    if (result.mode == 'PRICE') {
      if (result.priceScaled != null) {
        await widget.repository.upsertAssetPrice(
          assetId: result.assetId,
          priceScaled: result.priceScaled!,
          currency: asset.currency,
        );
      }
      if (result.dividendYieldBps != null) {
        await widget.repository.updateAssetDividendYield(
          assetId: result.assetId,
          dividendYieldBps: result.dividendYieldBps!,
        );
      }
    } else {
      final accounts = await widget.repository.listAccounts(result.childId);
      if (!mounted) return;
      final broker = accounts.firstWhere((a) => a.accountType == 'BROKERAGE', orElse: () => accounts.first);
      if (result.mode == 'BUY') {
        if (result.qtyScaled != null && result.priceScaled != null) {
          await widget.repository.recordTrade(
            childId: result.childId,
            brokerageAccountId: broker.id,
            assetId: result.assetId,
            isBuy: true,
            qtyScaled: result.qtyScaled!,
            priceScaled: result.priceScaled!,
            currentPriceScaled: result.currentPriceScaled,
            feeMinor: result.feeMinor,
            deductCash: result.deductCash,
            currency: asset.currency,
            note: asset.displayLabel,
          );
        }
      } else {
        if (result.amountMinor != null && result.amountMinor! > 0) {
          await widget.repository.recordDividend(
            childId: result.childId,
            accountId: broker.id,
            assetId: result.assetId,
            amountMinor: result.amountMinor!,
            currency: asset.currency,
            note: '${asset.displayLabel} 分红',
          );
        }
      }
    }
    if (!mounted) return;
    await widget.onChanged();
    if (!mounted) return;
    await _loadLists();
  }

  @override
  Widget build(BuildContext context) {
    final fam = widget.familyOverview;
    final filteredOverviews = _filterChildId == null
        ? fam.childrenOverviews
        : fam.childrenOverviews.where((e) => e.child.id == _filterChildId).toList();
    final filteredAssets = filteredOverviews.fold<int>(0, (s, e) => s + e.totalAssetsMinor);
    final filteredLiab = filteredOverviews.fold<int>(0, (s, e) => s + e.liabilitiesMinor);
    final filteredNet = filteredAssets - filteredLiab;

    final visibleLiabilities = <({String childName, LiabilityItem item})>[];
    for (final ov in filteredOverviews) {
      for (final l in ov.activeLiabilities) {
        visibleLiabilities.add((childName: ov.child.name, item: l));
      }
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
      children: [
        Container(
          width: double.infinity,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            gradient: AppColors.parentHeroGradient,
            borderRadius: BorderRadius.circular(26),
            boxShadow: AppColors.parentHeroShadow,
          ),
          child: Stack(
            children: [
              const Positioned(
                top: -40,
                right: -30,
                child: GlowOrb(size: 165, color: Color(0x2E8BB8FF)),
              ),
              const Positioned(
                bottom: -50,
                left: -20,
                child: GlowOrb(size: 140, color: Color(0x20FF9F68)),
              ),
              Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          _filterChildId == null ? '家庭代管净资产' : '当前筛选孩子净资产',
                          style: const TextStyle(color: Color(0xE0FFF9F2), fontSize: 13.5, fontWeight: FontWeight.w500),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                          decoration: BoxDecoration(
                            color: const Color(0x24FFFFFF),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: const Color(0x36FFFFFF), width: 0.8),
                          ),
                          child: Text(
                            '${fam.childrenOverviews.length} 个孩子账户',
                            style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      MoneyMath.formatMinor(filteredNet),
                      style: const TextStyle(color: Colors.white, fontSize: 33, fontWeight: FontWeight.w800, letterSpacing: -0.6),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      '总资产 ${MoneyMath.formatMinor(filteredAssets)}  −  负债 ${MoneyMath.formatMinor(filteredLiab)}',
                      style: const TextStyle(color: Color(0xCCFFF9F2), fontSize: 12),
                    ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  FilledButton.tonalIcon(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0x28FFFFFF),
                      foregroundColor: Colors.white,
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: _showTradeOrPriceDialog,
                    icon: const Icon(Icons.edit_note_rounded, size: 17),
                    label: const Text('买卖/分红/收盘价'),
                  ),
                  FilledButton.tonalIcon(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0x28FFFFFF),
                      foregroundColor: Colors.white,
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: _showAddAssetDialog,
                    icon: const Icon(Icons.add_chart_rounded, size: 16),
                    label: const Text('新增股票/ETF'),
                  ),
                  FilledButton.tonalIcon(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0x28FFFFFF),
                      foregroundColor: Colors.white,
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: _showFixAssetTypeDialog,
                    icon: const Icon(Icons.swap_horiz_rounded, size: 16),
                    label: const Text('修正类型'),
                  ),
                  FilledButton.tonalIcon(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0x28FFFFFF),
                      foregroundColor: Colors.white,
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: _showAddLiabilityDialog,
                    icon: const Icon(Icons.receipt_long_rounded, size: 16),
                    label: const Text('记小借条'),
                  ),
                  FilledButton.tonalIcon(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0x28FFFFFF),
                      foregroundColor: Colors.white,
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: _showSavingsMatchDialog,
                    icon: const Icon(Icons.card_giftcard_rounded, size: 16),
                    label: const Text('储蓄匹配金'),
                  ),
                  FilledButton.tonalIcon(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0x28FFFFFF),
                      foregroundColor: Colors.white,
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: widget.onAddChild,
                    icon: const Icon(Icons.person_add_alt_1_rounded, size: 16),
                    label: const Text('添加孩子'),
                  ),
                ],
              ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (fam.childrenOverviews.isNotEmpty) ...[
          Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      ChoiceChip(
                        label: const Text('全部孩子'),
                        selected: _filterChildId == null,
                        selectedColor: AppColors.parentSlate,
                        labelStyle: TextStyle(color: _filterChildId == null ? Colors.white : AppColors.inkSlate),
                        onSelected: (_) {
                          setState(() => _filterChildId = null);
                          _loadLists();
                        },
                      ),
                      const SizedBox(width: 8),
                      for (final ov in fam.childrenOverviews) ...[
                        ChoiceChip(
                          label: Text('${ov.child.avatarEmoji} ${ov.child.name}'),
                          selected: _filterChildId == ov.child.id,
                          selectedColor: AppColors.parentSlate,
                          labelStyle: TextStyle(color: _filterChildId == ov.child.id ? Colors.white : AppColors.inkSlate),
                          onSelected: (_) {
                            setState(() => _filterChildId = ov.child.id);
                            _loadLists();
                          },
                        ),
                        const SizedBox(width: 8),
                      ],
                    ],
                  ),
                ),
              ),
              TextButton.icon(
                style: TextButton.styleFrom(
                  foregroundColor: const Color(0xFFC52824),
                  visualDensity: VisualDensity.compact,
                ),
                onPressed: _confirmDeleteChild,
                icon: const Icon(Icons.person_remove_outlined, size: 17),
                label: const Text('删除孩子'),
              ),
            ],
          ),
          const SizedBox(height: 12),
        ],
        // 小借条管理卡
        SoftCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('小借条 / 预支（${visibleLiabilities.length}）', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                  TextButton.icon(
                    onPressed: _showAddLiabilityDialog,
                    icon: const Icon(Icons.add_rounded, size: 16),
                    label: const Text('记小借条'),
                  ),
                ],
              ),
              if (visibleLiabilities.isEmpty)
                const Text('目前没有未还清的小借条，信用满分！', style: TextStyle(fontSize: 13, color: AppColors.inkMuted))
              else
                for (var i = 0; i < visibleLiabilities.length; i++) ...[
                  if (i > 0) ...[
                    const SizedBox(height: 8),
                    const DashedDivider(),
                    const SizedBox(height: 8),
                  ],
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                StatusBadge(text: visibleLiabilities[i].childName, bg: AppColors.pendingBg, fg: AppColors.pendingInk),
                                Text(visibleLiabilities[i].item.title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text(
                              '已还 ${MoneyMath.formatMinor(visibleLiabilities[i].item.repaidMinor)} / ${MoneyMath.formatMinor(visibleLiabilities[i].item.principalMinor)} · 剩 ${MoneyMath.formatMinor(visibleLiabilities[i].item.remainingMinor)}',
                              style: const TextStyle(fontSize: 12, color: AppColors.inkMuted),
                            ),
                          ],
                        ),
                      ),
                      FilledButton.tonal(
                        style: FilledButton.styleFrom(visualDensity: VisualDensity.compact),
                        onPressed: () => _showRepayDialog(visibleLiabilities[i].item, visibleLiabilities[i].childName),
                        child: const Text('记录还款'),
                      ),
                    ],
                  ),
                ],
            ],
          ),
        ),
        const SizedBox(height: 14),
        SoftCard(
          color: AppColors.pendingBg,
          borderColor: AppColors.pendingBorder,
          radius: 22,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: const Color(0xC8FFFFFF),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: const Icon(Icons.notifications_active_rounded, size: 16, color: AppColors.pendingInk),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '待确认事项（${_pending.length}）',
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.pendingInk),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (_loading)
                const Text('读取中…')
              else if (_pending.isEmpty)
                const Text('暂无待审核的红包或零花申请。', style: TextStyle(fontSize: 13))
              else
                for (var i = 0; i < _pending.length; i++) ...[
                  if (i > 0) ...[
                    const SizedBox(height: 8),
                    const DashedDivider(),
                    const SizedBox(height: 8),
                  ],
                  _PendingRow(
                    tx: _pending[i],
                    onApprove: () => _review(_pending[i], true),
                    onReject: () => _review(_pending[i], false),
                  ),
                ],
            ],
          ),
        ),
        const SizedBox(height: 14),
        SoftCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('已确认流水 · 只冲正不硬删', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
              const SizedBox(height: 10),
              if (_confirmed.isEmpty)
                const Text('暂无已确认流水。', style: TextStyle(fontSize: 13, color: AppColors.inkMuted))
              else
                for (var i = 0; i < _confirmed.length; i++) ...[
                  if (i > 0) ...[
                    const SizedBox(height: 8),
                    const DashedDivider(),
                    const SizedBox(height: 8),
                  ],
                  _ConfirmedRow(tx: _confirmed[i], onReverse: () => _reverse(_confirmed[i])),
                ],
            ],
          ),
        ),
        const SizedBox(height: 14),
        // 奖励积分与兑换卡
        SoftCard(
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFFFFF8E1), Color(0xFFFFF1E6)],
          ),
          borderColor: const Color(0xFFFFE09E),
          radius: 22,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFC107),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.star_rounded, color: Colors.white, size: 19),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('奖励积分与兑换', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: AppColors.inkSlate)),
                        Text(
                          '当前比例：1 积分 = ${MoneyMath.formatMinor(fam.pointsRateMinor)}',
                          style: const TextStyle(fontSize: 12, color: AppColors.pendingInk, fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.pendingInk,
                      side: const BorderSide(color: Color(0xFFE0B85A)),
                      visualDensity: VisualDensity.compact,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    onPressed: _showPointsRateDialog,
                    child: const Text('设置比例'),
                  ),
                ],
              ),
              if (filteredOverviews.isNotEmpty) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    for (final ov in filteredOverviews)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: const Color(0xD8FFFFFF),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '${ov.child.avatarEmoji} ${ov.child.name}：${ov.pointsBalance} 积分（≈ ${MoneyMath.formatMinor(ov.pointsCashValueMinor)}）',
                          style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: AppColors.inkSlate),
                        ),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.coralMid,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        padding: const EdgeInsets.symmetric(vertical: 10),
                      ),
                      onPressed: _showAddPointsDialog,
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: const Text('奖励积分'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.parentSlate,
                        backgroundColor: const Color(0xD8FFFFFF),
                        side: const BorderSide(color: Color(0xFFE0B85A)),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        padding: const EdgeInsets.symmetric(vertical: 10),
                      ),
                      onPressed: _showRedeemPointsDialog,
                      icon: const Icon(Icons.redeem_rounded, size: 17),
                      label: const Text('兑换现金'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFFA05B52),
                      backgroundColor: const Color(0xFFFCEEEB),
                      side: const BorderSide(color: Color(0xFFE7C5BE)),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    ),
                    onPressed: _showPenaltyPointsDialog,
                    icon: const Icon(Icons.remove_circle_outline_rounded, size: 16),
                    label: const Text('扣积分'),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        // 礼物商店管理
        SoftCard(
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFFFFF0E0), Color(0xFFFFE8D0)],
          ),
          borderColor: const Color(0xFFFFD0A0),
          radius: 22,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: const Color(0xFFFF9A5A),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.card_giftcard_rounded, color: Colors.white, size: 18),
                  ),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('礼物商店管理', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: AppColors.inkSlate)),
                        Text(
                          '配置礼物：积分与现金可同时扣（组合价）',
                          style: TextStyle(fontSize: 12, color: AppColors.inkMuted, fontWeight: FontWeight.w500),
                        ),
                      ],
                    ),
                  ),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFFC45A2A),
                      side: const BorderSide(color: Color(0xFFE8B080)),
                      visualDensity: VisualDensity.compact,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    onPressed: _showGiftManageSheet,
                    child: const Text('管理礼物'),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        // 家长密码与安全
        SoftCard(
          child: Row(
            children: [
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('家长密码与安全', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                    SizedBox(height: 4),
                    Text(
                      '进入代管台需验证家长密码，可随时修改密码与密保提示。',
                      style: TextStyle(fontSize: 12, color: AppColors.inkMuted, height: 1.4),
                    ),
                  ],
                ),
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.parentSlate,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                onPressed: _changeParentPassword,
                icon: const Icon(Icons.lock_reset_rounded, size: 16),
                label: const Text('修改密码'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        // 汇率设置卡
        SoftCard(
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('多币种汇率设置', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 4),
                    Text(
                      fam.fxRates.map((f) => '1 ${f.baseCurrency} = ${MoneyMath.formatFxRate(f.rateScaled)} CNY').join('  ·  '),
                      style: const TextStyle(fontSize: 12, color: AppColors.inkMuted),
                    ),
                  ],
                ),
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.parentSlate,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                onPressed: _showFxSettingsDialog,
                icon: const Icon(Icons.currency_exchange_rounded, size: 16),
                label: const Text('调整'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        SoftCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('备份与演示数据', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              const Text(
                '导出全部 12 张本地表为 JSON 备份，换手机后可一键恢复（兼容旧版 9/10 表备份）；备份不含家长密码，导入不会覆盖本机密码；清空演示数据会保留当前积分兑换比例。',
                style: TextStyle(fontSize: 12, color: AppColors.inkMuted, height: 1.4),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.parentSlate,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        padding: const EdgeInsets.symmetric(vertical: 11),
                      ),
                      onPressed: _busyBackup ? null : _exportBackup,
                      icon: const Icon(Icons.upload_file_rounded, size: 18),
                      label: const Text('导出备份 (JSON)'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.parentSlate,
                        side: const BorderSide(color: Color(0x552B3A55)),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        padding: const EdgeInsets.symmetric(vertical: 11),
                      ),
                      onPressed: _busyBackup ? null : _importBackup,
                      icon: const Icon(Icons.download_for_offline_rounded, size: 18),
                      label: const Text('导入备份'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              const DashedDivider(),
              const SizedBox(height: 12),
              Row(
                children: [
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('清空演示数据', style: TextStyle(fontWeight: FontWeight.w600)),
                        SizedBox(height: 2),
                        Text('保留基础亲友标签与人民币字典，自动重建防硬删双触发器。', style: TextStyle(fontSize: 12, color: AppColors.inkMuted)),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFFC52824),
                      side: const BorderSide(color: Color(0x66C52824)),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    onPressed: _busyBackup ? null : _confirmClearDemoData,
                    child: const Text('清空'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _AddLiabilityResult {
  const _AddLiabilityResult({
    required this.childId,
    required this.title,
    required this.principalMinor,
    this.note,
  });

  final int childId;
  final String title;
  final int principalMinor;
  final String? note;
}

class _AddLiabilityDialog extends StatefulWidget {
  const _AddLiabilityDialog({required this.children, required this.initialChildId});

  final List<ChildProfile> children;
  final int initialChildId;

  @override
  State<_AddLiabilityDialog> createState() => _AddLiabilityDialogState();
}

class _AddLiabilityDialogState extends State<_AddLiabilityDialog> {
  final _titleCtrl = TextEditingController();
  final _amountCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  late int _childId;

  @override
  void initState() {
    super.initState();
    _childId = widget.initialChildId;
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _amountCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppColors.creamCard,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      title: const Text('记小借条 / 预支'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButtonFormField<int>(
              key: ValueKey('liab_child_$_childId'),
              value: _childId,
              decoration: const InputDecoration(labelText: '归属孩子'),
              items: widget.children.map((c) => DropdownMenuItem(value: c.id, child: Text('${c.avatarEmoji} ${c.name}'))).toList(),
              onChanged: (v) => setState(() => _childId = v ?? _childId),
            ),
            const SizedBox(height: 8),
            TextField(controller: _titleCtrl, decoration: const InputDecoration(labelText: '事项（如：向爸妈预支乐高）')),
            const SizedBox(height: 8),
            TextField(
              controller: _amountCtrl,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: '预支金额（元）'),
            ),
            const SizedBox(height: 8),
            TextField(controller: _noteCtrl, decoration: const InputDecoration(labelText: '约定备注（可选）')),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('取消')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppColors.parentSlate),
          onPressed: () {
            final title = _titleCtrl.text.trim();
            final amt = MoneyMath.parseMajorToMinor(_amountCtrl.text);
            if (title.isEmpty || amt == null || amt <= 0) {
              Navigator.of(context).pop();
              return;
            }
            Navigator.of(context).pop(_AddLiabilityResult(childId: _childId, title: title, principalMinor: amt, note: _noteCtrl.text.trim()));
          },
          child: const Text('保存借条'),
        ),
      ],
    );
  }
}

class _RepayLiabilityResult {
  const _RepayLiabilityResult({required this.repayMinor, required this.deductCash});

  final int repayMinor;
  final bool deductCash;
}

class _RepayLiabilityDialog extends StatefulWidget {
  const _RepayLiabilityDialog({required this.item, required this.childName});

  final LiabilityItem item;
  final String childName;

  @override
  State<_RepayLiabilityDialog> createState() => _RepayLiabilityDialogState();
}

class _RepayLiabilityDialogState extends State<_RepayLiabilityDialog> {
  late final TextEditingController _amountCtrl;
  bool _deductCash = true;

  @override
  void initState() {
    super.initState();
    _amountCtrl = TextEditingController(text: (widget.item.remainingMinor / 100).toStringAsFixed(2));
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppColors.creamCard,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      title: Text('记录还款 · ${widget.childName}'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('${widget.item.title}（待还 ${MoneyMath.formatMinor(widget.item.remainingMinor)}）', style: const TextStyle(fontSize: 13)),
          const SizedBox(height: 10),
          TextField(
            controller: _amountCtrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: '本次还款金额（元）'),
          ),
          const SizedBox(height: 6),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: const Text('从孩子现金账户扣除', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
            subtitle: Text(_deductCash ? '开启：记一笔还款支出，现金真实减少' : '关闭：仅标记借条已还，不扣现金', style: const TextStyle(fontSize: 11.5)),
            value: _deductCash,
            activeColor: AppColors.coralStart,
            onChanged: (v) => setState(() => _deductCash = v),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('取消')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppColors.parentSlate),
          onPressed: () {
            final amt = MoneyMath.parseMajorToMinor(_amountCtrl.text);
            if (amt == null || amt <= 0) {
              Navigator.of(context).pop();
              return;
            }
            Navigator.of(context).pop(_RepayLiabilityResult(repayMinor: amt, deductCash: _deductCash));
          },
          child: const Text('确认还款'),
        ),
      ],
    );
  }
}

class _SavingsMatchResult {
  const _SavingsMatchResult({required this.childId, required this.amountMinor, this.note});

  final int childId;
  final int amountMinor;
  final String? note;
}

class _SavingsMatchDialog extends StatefulWidget {
  const _SavingsMatchDialog({required this.children, required this.initialChildId});

  final List<ChildProfile> children;
  final int initialChildId;

  @override
  State<_SavingsMatchDialog> createState() => _SavingsMatchDialogState();
}

class _SavingsMatchDialogState extends State<_SavingsMatchDialog> {
  final _amountCtrl = TextEditingController(text: '50');
  final _noteCtrl = TextEditingController(text: '坚持储蓄 10% 鼓励');
  late int _childId;

  @override
  void initState() {
    super.initState();
    _childId = widget.initialChildId;
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppColors.creamCard,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      title: const Text('发放储蓄 / 定投匹配金'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButtonFormField<int>(
              key: ValueKey('match_child_$_childId'),
              value: _childId,
              decoration: const InputDecoration(labelText: '奖励给哪个孩子'),
              items: widget.children.map((c) => DropdownMenuItem(value: c.id, child: Text('${c.avatarEmoji} ${c.name}'))).toList(),
              onChanged: (v) => setState(() => _childId = v ?? _childId),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _amountCtrl,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: '匹配金金额（元）'),
            ),
            const SizedBox(height: 8),
            TextField(controller: _noteCtrl, decoration: const InputDecoration(labelText: '鼓励说明')),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('取消')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppColors.growTeal),
          onPressed: () {
            final amt = MoneyMath.parseMajorToMinor(_amountCtrl.text);
            if (amt == null || amt <= 0) {
              Navigator.of(context).pop();
              return;
            }
            Navigator.of(context).pop(_SavingsMatchResult(childId: _childId, amountMinor: amt, note: _noteCtrl.text.trim()));
          },
          child: const Text('确认发放'),
        ),
      ],
    );
  }
}

class _FxSettingsResult {
  const _FxSettingsResult({required this.hkdRateScaled, required this.usdRateScaled});

  final int hkdRateScaled;
  final int usdRateScaled;
}

class _FxSettingsDialog extends StatefulWidget {
  const _FxSettingsDialog({required this.currentRates});

  final List<FxRateInfo> currentRates;

  @override
  State<_FxSettingsDialog> createState() => _FxSettingsDialogState();
}

class _FxSettingsDialogState extends State<_FxSettingsDialog> {
  late final TextEditingController _hkdCtrl;
  late final TextEditingController _usdCtrl;

  @override
  void initState() {
    super.initState();
    final hkd = widget.currentRates.firstWhere(
      (f) => f.baseCurrency == 'HKD',
      orElse: () => const FxRateInfo(baseCurrency: 'HKD', quoteCurrency: 'CNY', rateScaled: 920000, rateDate: ''),
    );
    final usd = widget.currentRates.firstWhere(
      (f) => f.baseCurrency == 'USD',
      orElse: () => const FxRateInfo(baseCurrency: 'USD', quoteCurrency: 'CNY', rateScaled: 7200000, rateDate: ''),
    );
    _hkdCtrl = TextEditingController(text: MoneyMath.formatFxRate(hkd.rateScaled));
    _usdCtrl = TextEditingController(text: MoneyMath.formatFxRate(usd.rateScaled));
  }

  @override
  void dispose() {
    _hkdCtrl.dispose();
    _usdCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppColors.creamCard,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      title: const Text('多币种汇率设置'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _hkdCtrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: '1 HKD 兑换 CNY'),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _usdCtrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: '1 USD 兑换 CNY'),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('取消')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppColors.parentSlate),
          onPressed: () {
            final hkd = MoneyMath.parseFxRateScaled(_hkdCtrl.text);
            final usd = MoneyMath.parseFxRateScaled(_usdCtrl.text);
            if (hkd == null || usd == null) {
              Navigator.of(context).pop();
              return;
            }
            Navigator.of(context).pop(_FxSettingsResult(hkdRateScaled: hkd, usdRateScaled: usd));
          },
          child: const Text('保存并重算'),
        ),
      ],
    );
  }
}

class _ReverseTxDialog extends StatefulWidget {
  const _ReverseTxDialog({required this.tx});

  final LedgerTxItem tx;

  @override
  State<_ReverseTxDialog> createState() => _ReverseTxDialogState();
}

class _ReverseTxDialogState extends State<_ReverseTxDialog> {
  final _ctrl = TextEditingController(text: '录入有误，冲正留痕');

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppColors.creamCard,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      title: Text('冲正 [${widget.tx.childName}] #${widget.tx.id}'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('已确认流水禁止硬删除，将插入一条反向冲正单并保留原始留痕。'),
          const SizedBox(height: 10),
          TextField(controller: _ctrl, decoration: const InputDecoration(hintText: '填写冲正原因')),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('取消')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppColors.parentSlate),
          onPressed: () => Navigator.of(context).pop(_ctrl.text),
          child: const Text('确认冲正'),
        ),
      ],
    );
  }
}

class _DeleteChildDialog extends StatefulWidget {
  const _DeleteChildDialog({
    required this.children,
    required this.initialChildId,
  });

  final List<ChildProfile> children;
  final int initialChildId;

  @override
  State<_DeleteChildDialog> createState() => _DeleteChildDialogState();
}

class _DeleteChildDialogState extends State<_DeleteChildDialog> {
  late int _targetId;

  @override
  void initState() {
    super.initState();
    _targetId = widget.initialChildId;
  }

  @override
  Widget build(BuildContext context) {
    final target = widget.children.firstWhere((c) => c.id == _targetId, orElse: () => widget.children.first);
    return AlertDialog(
      backgroundColor: AppColors.creamCard,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      title: Text('删除孩子「${target.name}」？'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.children.length > 1) ...[
            DropdownButtonFormField<int>(
              key: ValueKey('del_child_$_targetId'),
              value: _targetId,
              decoration: const InputDecoration(labelText: '选择要删除的孩子'),
              items: widget.children
                  .map((c) => DropdownMenuItem(value: c.id, child: Text('${c.avatarEmoji} ${c.name}')))
                  .toList(),
              onChanged: (v) {
                if (v != null) setState(() => _targetId = v);
              },
            ),
            const SizedBox(height: 12),
          ],
          Text(
            '此操作将永久删除「${target.avatarEmoji} ${target.name}」名下的全部账户、流水、持仓、心愿与小借条；其他孩子、亲友标签和公共股票/ETF 字典完全不受影响。\n\n操作不可恢复，删除后会自动重建防硬删双触发器继续保护其余账本。',
            style: const TextStyle(fontSize: 13.5, height: 1.5, color: AppColors.inkSlate),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('取消')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: const Color(0xFFC52824)),
          onPressed: () => Navigator.of(context).pop(_targetId),
          child: const Text('确认删除'),
        ),
      ],
    );
  }
}

class _AddAssetResult {
  const _AddAssetResult({
    required this.symbol,
    required this.name,
    required this.assetType,
    required this.market,
    required this.currency,
    this.thesisNote,
    this.dividendYieldBps = 0,
    this.childId,
    this.qtyScaled,
    this.costPriceScaled,
    this.currentPriceScaled,
    this.feeMinor = 0,
    this.deductCash = false,
  });

  final String symbol;
  final String name;
  final String assetType;
  final String market;
  final String currency;
  final String? thesisNote;
  final int dividendYieldBps;
  final int? childId;
  final int? qtyScaled;
  final int? costPriceScaled;
  final int? currentPriceScaled;
  final int feeMinor;
  final bool deductCash;
}

class _AddAssetDialog extends StatefulWidget {
  const _AddAssetDialog({
    required this.children,
    required this.templates,
    required this.initialChildId,
  });

  final List<ChildProfile> children;
  final List<SavedStockTemplate> templates;
  final int? initialChildId;

  @override
  State<_AddAssetDialog> createState() => _AddAssetDialogState();
}

class _AddAssetDialogState extends State<_AddAssetDialog> {
  final _symbolCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();
  final _thesisCtrl = TextEditingController();
  final _yieldCtrl = TextEditingController();
  final _qtyCtrl = TextEditingController();
  final _costCtrl = TextEditingController();
  final _currentPriceCtrl = TextEditingController();
  final _feeCtrl = TextEditingController(text: '0');

  String _assetType = 'ETF';
  String _market = 'CN_A';
  String _currency = 'CNY';
  late bool _withInitialPosition;
  int? _selectedChildId;
  bool _deductCash = false;
  bool _showSuggestions = false;
  String _activeQuery = '';

  @override
  void initState() {
    super.initState();
    _withInitialPosition = widget.children.isNotEmpty;
    _selectedChildId = widget.initialChildId;
  }

  @override
  void dispose() {
    _symbolCtrl.dispose();
    _nameCtrl.dispose();
    _thesisCtrl.dispose();
    _yieldCtrl.dispose();
    _qtyCtrl.dispose();
    _costCtrl.dispose();
    _currentPriceCtrl.dispose();
    _feeCtrl.dispose();
    super.dispose();
  }

  List<SavedStockTemplate> get _matchedTemplates {
    if (!_showSuggestions || widget.templates.isEmpty) return const [];
    final q = _activeQuery.trim().toLowerCase();
    if (q.isEmpty) return const [];
    return widget.templates
        .where((t) =>
            t.symbol.toLowerCase().contains(q) ||
            t.name.toLowerCase().contains(q))
        .take(5)
        .toList();
  }

  void _applyTemplate(SavedStockTemplate t) {
    setState(() {
      _assetType = t.assetType == 'STOCK' ? 'STOCK' : 'ETF';
      _symbolCtrl.text = t.symbol;
      _nameCtrl.text = t.name;
      _market = t.market;
      _currency = t.currency;
      _thesisCtrl.text = t.thesisNote ?? '';
      if (t.dividendYieldBps > 0) {
        _yieldCtrl.text = (t.dividendYieldBps / 100.0).toStringAsFixed(2);
      }
      if (_currentPriceCtrl.text.trim().isEmpty &&
          t.latestPriceScaled != null &&
          t.latestPriceScaled! > 0) {
        _currentPriceCtrl.text = MoneyMath.formatPrice(t.latestPriceScaled!);
      }
      _showSuggestions = false;
      _activeQuery = '';
    });
  }

  Widget _buildSuggestionBox(List<SavedStockTemplate> matches) {
    if (matches.isEmpty) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(top: 6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE6DEC8)),
        boxShadow: AppColors.softShadow,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < matches.length; i++) ...[
            if (i > 0)
              const Divider(height: 1, color: Color(0xFFF0E8DB)),
            InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => _applyTemplate(matches[i]),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: matches[i].assetType == 'ETF' ? AppColors.etfBg : AppColors.stockBg,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        matches[i].symbol,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: matches[i].assetType == 'ETF' ? AppColors.etfIcon : AppColors.stockIcon,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        matches[i].name,
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.inkSlate),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Text(
                      matches[i].latestPriceScaled != null && matches[i].latestPriceScaled! > 0
                          ? '${matches[i].currency} ${MoneyMath.formatPrice(matches[i].latestPriceScaled!)}'
                          : matches[i].market,
                      style: const TextStyle(fontSize: 11, color: AppColors.inkMuted),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final matches = _matchedTemplates;
    return AlertDialog(
      backgroundColor: AppColors.creamCard,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      title: const Text('新增股票 / ETF 标的'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.templates.isNotEmpty) ...[
              const Text(
                '已保存标的快捷回填',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.inkMuted),
              ),
              const SizedBox(height: 6),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final t in widget.templates) ...[
                      ActionChip(
                        avatar: Icon(
                          t.assetType == 'ETF' ? Icons.shopping_basket_rounded : Icons.park_rounded,
                          size: 14,
                          color: t.assetType == 'ETF' ? AppColors.etfIcon : AppColors.stockIcon,
                        ),
                        label: Text(t.displayLabel, style: const TextStyle(fontSize: 11.5)),
                        backgroundColor: t.assetType == 'ETF' ? AppColors.etfBg : AppColors.stockBg,
                        onPressed: () => _applyTemplate(t),
                      ),
                      const SizedBox(width: 6),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 10),
            ],
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'ETF', label: Text('ETF')),
                ButtonSegment(value: 'STOCK', label: Text('股票')),
              ],
              selected: {_assetType},
              onSelectionChanged: (s) => setState(() => _assetType = s.first),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _symbolCtrl,
              textCapitalization: TextCapitalization.characters,
              onChanged: (v) => setState(() {
                _activeQuery = v;
                _showSuggestions = v.trim().isNotEmpty;
              }),
              decoration: const InputDecoration(labelText: '代码（如 510300 / AAPL / 00700）'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _nameCtrl,
              onChanged: (v) => setState(() {
                _activeQuery = v;
                _showSuggestions = v.trim().isNotEmpty;
              }),
              decoration: const InputDecoration(labelText: '名称（如 沪深300ETF / 苹果）'),
            ),
            _buildSuggestionBox(matches),
            const SizedBox(height: 8),
            TextField(
              controller: _thesisCtrl,
              decoration: const InputDecoration(labelText: '一句话买入理由（给孩子看的）'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _yieldCtrl,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: '预计年股息率 %（可选，默认 0 无股息，如 4.5）'),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    key: ValueKey('add_asset_market_$_market'),
                    value: _market,
                    decoration: const InputDecoration(labelText: '市场'),
                    items: const [
                      DropdownMenuItem(value: 'CN_A', child: Text('CN_A')),
                      DropdownMenuItem(value: 'HK', child: Text('HK')),
                      DropdownMenuItem(value: 'US', child: Text('US')),
                    ],
                    onChanged: (v) {
                      setState(() {
                        _market = v ?? 'CN_A';
                        if (_market == 'CN_A') _currency = 'CNY';
                        if (_market == 'HK') _currency = 'HKD';
                        if (_market == 'US') _currency = 'USD';
                      });
                    },
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: DropdownButtonFormField<String>(
                    key: ValueKey('add_asset_cur_$_currency'),
                    value: _currency,
                    decoration: const InputDecoration(labelText: '币种'),
                    items: const [
                      DropdownMenuItem(value: 'CNY', child: Text('CNY')),
                      DropdownMenuItem(value: 'HKD', child: Text('HKD')),
                      DropdownMenuItem(value: 'USD', child: Text('USD')),
                    ],
                    onChanged: (v) => setState(() => _currency = v ?? _currency),
                  ),
                ),
              ],
            ),
            if (widget.children.isNotEmpty) ...[
              const SizedBox(height: 12),
              const DashedDivider(),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text('同时录入初始持仓', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                subtitle: const Text('支持填成本价、现价并选择是否扣减现金', style: TextStyle(fontSize: 11.5)),
                value: _withInitialPosition,
                activeColor: AppColors.parentSlate,
                onChanged: (v) => setState(() => _withInitialPosition = v),
              ),
              if (_withInitialPosition) ...[
                DropdownButtonFormField<int>(
                  key: ValueKey('add_asset_child_$_selectedChildId'),
                  value: _selectedChildId,
                  decoration: const InputDecoration(labelText: '归属孩子'),
                  items: widget.children
                      .map((c) => DropdownMenuItem(value: c.id, child: Text('${c.avatarEmoji} ${c.name}')))
                      .toList(),
                  onChanged: (v) => setState(() => _selectedChildId = v ?? _selectedChildId),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _qtyCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: '持股 / 份数（如 100）'),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _costCtrl,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: const InputDecoration(labelText: '成本价（必填）'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _currentPriceCtrl,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: const InputDecoration(labelText: '现价（可空=成本）'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _feeCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: '手续费（可选，默认 0）'),
                ),
                const SizedBox(height: 6),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: const Text('从孩子的现金账户扣除', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                  subtitle: Text(
                    _deductCash
                        ? '开启：记录负数 BUY 流水，真实扣减孩子现金余额'
                        : '关闭：适用于期初已有持仓或长辈赠与，不扣减现金余额',
                    style: const TextStyle(fontSize: 11.5),
                  ),
                  value: _deductCash,
                  activeColor: AppColors.coralStart,
                  onChanged: (v) => setState(() => _deductCash = v),
                ),
              ],
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('取消')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppColors.parentSlate),
          onPressed: () {
            final sym = _symbolCtrl.text.trim().toUpperCase();
            final name = _nameCtrl.text.trim();
            if (sym.isEmpty || name.isEmpty) {
              Navigator.of(context).pop();
              return;
            }
            final qtyScaled = _withInitialPosition ? MoneyMath.parseQtyScaled(_qtyCtrl.text) : null;
            final costScaled = _withInitialPosition ? MoneyMath.parsePriceScaled(_costCtrl.text) : null;
            final curScaled = _withInitialPosition && _currentPriceCtrl.text.trim().isNotEmpty
                ? MoneyMath.parsePriceScaled(_currentPriceCtrl.text)
                : null;
            final feeMinor = _withInitialPosition ? (MoneyMath.parseMajorToMinor(_feeCtrl.text) ?? 0) : 0;

            Navigator.of(context).pop(
              _AddAssetResult(
                symbol: sym,
                name: name,
                assetType: _assetType,
                market: _market,
                currency: _currency,
                thesisNote: _thesisCtrl.text.trim(),
                dividendYieldBps: MoneyMath.parseYieldBps(_yieldCtrl.text) ?? 0,
                childId: (_withInitialPosition && qtyScaled != null && qtyScaled > 0 && costScaled != null)
                    ? _selectedChildId
                    : null,
                qtyScaled: qtyScaled,
                costPriceScaled: costScaled,
                currentPriceScaled: curScaled,
                feeMinor: feeMinor,
                deductCash: _deductCash,
              ),
            );
          },
          child: const Text('保存标的'),
        ),
      ],
    );
  }
}

class _TradeOrPriceResult {
  const _TradeOrPriceResult({
    required this.mode,
    required this.childId,
    required this.assetId,
    this.qtyScaled,
    this.priceScaled,
    this.currentPriceScaled,
    this.feeMinor = 0,
    this.deductCash = true,
    this.amountMinor,
    this.dividendYieldBps,
  });

  final String mode;
  final int childId;
  final int assetId;
  final int? qtyScaled;
  final int? priceScaled;
  final int? currentPriceScaled;
  final int feeMinor;
  final bool deductCash;
  final int? amountMinor;
  final int? dividendYieldBps;
}

class _TradeOrPriceDialog extends StatefulWidget {
  const _TradeOrPriceDialog({
    required this.assets,
    required this.children,
    required this.initialChildId,
  });

  final List<AssetInfo> assets;
  final List<ChildProfile> children;
  final int initialChildId;

  @override
  State<_TradeOrPriceDialog> createState() => _TradeOrPriceDialogState();
}

class _TradeOrPriceDialogState extends State<_TradeOrPriceDialog> {
  final _qtyCtrl = TextEditingController(text: '100');
  final _priceCtrl = TextEditingController(text: '4.10');
  final _currentPriceCtrl = TextEditingController();
  final _feeCtrl = TextEditingController(text: '0');
  final _amountCtrl = TextEditingController(text: '20');
  final _yieldCtrl = TextEditingController();

  late int _selectedChildId;
  late int _selectedAssetId;
  String _mode = 'BUY';
  bool _deductCash = true;

  @override
  void initState() {
    super.initState();
    _selectedChildId = widget.initialChildId;
    _selectedAssetId = widget.assets.first.id;
    _syncYieldCtrl(widget.assets.first);
  }

  void _syncYieldCtrl(AssetInfo asset) {
    _yieldCtrl.text = asset.dividendYieldBps > 0 ? (asset.dividendYieldBps / 100.0).toStringAsFixed(2) : '';
  }

  @override
  void dispose() {
    _qtyCtrl.dispose();
    _priceCtrl.dispose();
    _currentPriceCtrl.dispose();
    _feeCtrl.dispose();
    _amountCtrl.dispose();
    _yieldCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppColors.creamCard,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      title: const Text('家长代管记录'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'BUY', label: Text('买入')),
                ButtonSegment(value: 'DIVIDEND', label: Text('分红')),
                ButtonSegment(value: 'PRICE', label: Text('估值/股息')),
              ],
              selected: {_mode},
              onSelectionChanged: (s) => setState(() => _mode = s.first),
            ),
            const SizedBox(height: 10),
            if (_mode != 'PRICE')
              DropdownButtonFormField<int>(
                key: ValueKey('trade_child_$_selectedChildId'),
                value: _selectedChildId,
                decoration: const InputDecoration(labelText: '归属孩子'),
                items: widget.children
                    .map((c) => DropdownMenuItem(value: c.id, child: Text('${c.avatarEmoji} ${c.name}')))
                    .toList(),
                onChanged: (v) => setState(() => _selectedChildId = v ?? _selectedChildId),
              ),
            const SizedBox(height: 8),
            DropdownButtonFormField<int>(
              key: ValueKey('trade_asset_$_selectedAssetId'),
              value: _selectedAssetId,
              decoration: const InputDecoration(labelText: '标的（代码 · 名称）'),
              items: widget.assets
                  .map((a) => DropdownMenuItem(value: a.id, child: Text(a.displayLabel)))
                  .toList(),
              onChanged: (v) {
                if (v == null) return;
                setState(() {
                  _selectedAssetId = v;
                  final found = widget.assets.where((a) => a.id == v).toList();
                  if (found.isNotEmpty) _syncYieldCtrl(found.first);
                });
              },
            ),
            const SizedBox(height: 8),
            if (_mode == 'BUY') ...[
              TextField(
                controller: _qtyCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: '成交份数'),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _priceCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(labelText: '成本/成交价'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _currentPriceCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(labelText: '现价（可选）'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _feeCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: '手续费（默认 0）'),
              ),
              const SizedBox(height: 4),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text('从孩子的现金账户扣除', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                subtitle: Text(
                  _deductCash ? '开启：扣减孩子现金余额' : '关闭：期初/赠与持仓，不扣现金',
                  style: const TextStyle(fontSize: 11.5),
                ),
                value: _deductCash,
                activeColor: AppColors.coralStart,
                onChanged: (v) => setState(() => _deductCash = v),
              ),
            ] else if (_mode == 'DIVIDEND') ...[
              TextField(
                controller: _amountCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: '分红金额（元）'),
              ),
            ] else ...[
              TextField(
                controller: _priceCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: '最新收盘价（可留空只改股息率）'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _yieldCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: '预计年股息率 %（填 0 或留空为无股息）'),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('取消')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppColors.parentSlate),
          onPressed: () {
            Navigator.of(context).pop(
              _TradeOrPriceResult(
                mode: _mode,
                childId: _selectedChildId,
                assetId: _selectedAssetId,
                qtyScaled: MoneyMath.parseQtyScaled(_qtyCtrl.text),
                priceScaled: MoneyMath.parsePriceScaled(_priceCtrl.text),
                currentPriceScaled: _currentPriceCtrl.text.trim().isNotEmpty
                    ? MoneyMath.parsePriceScaled(_currentPriceCtrl.text)
                    : null,
                feeMinor: MoneyMath.parseMajorToMinor(_feeCtrl.text) ?? 0,
                deductCash: _deductCash,
                amountMinor: MoneyMath.parseMajorToMinor(_amountCtrl.text),
                dividendYieldBps: _mode == 'PRICE' ? (MoneyMath.parseYieldBps(_yieldCtrl.text) ?? 0) : null,
              ),
            );
          },
          child: const Text('保存'),
        ),
      ],
    );
  }
}

class _PendingRow extends StatelessWidget {
  const _PendingRow({required this.tx, required this.onApprove, required this.onReject});

  final LedgerTxItem tx;
  final VoidCallback onApprove;
  final VoidCallback onReject;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  StatusBadge(text: tx.childName, bg: AppColors.parentSlate, fg: Colors.white),
                  Text(tx.displayTitle, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                ],
              ),
              const SizedBox(height: 3),
              Text(
                '${tx.txDate} · ${tx.accountName} · ${MoneyMath.formatMinor(tx.amountMinor, signed: true)}',
                style: const TextStyle(fontSize: 12, color: AppColors.inkMuted),
              ),
            ],
          ),
        ),
        TextButton(onPressed: onReject, child: const Text('驳回')),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.parentSlate,
            visualDensity: VisualDensity.compact,
          ),
          onPressed: onApprove,
          child: const Text('确认'),
        ),
      ],
    );
  }
}

class _ConfirmedRow extends StatelessWidget {
  const _ConfirmedRow({required this.tx, required this.onReverse});

  final LedgerTxItem tx;
  final VoidCallback onReverse;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  StatusBadge(text: tx.childName, bg: AppColors.softTrack, fg: AppColors.inkSlate),
                  Text(
                    '#${tx.id} ${tx.displayTitle}',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      decoration: tx.isReversed ? TextDecoration.lineThrough : null,
                      color: tx.isReversed ? AppColors.inkMuted : AppColors.inkSlate,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                '${tx.txDate} · ${MoneyMath.formatMinor(tx.amountMinor, signed: true)}',
                style: const TextStyle(fontSize: 12, color: AppColors.inkMuted),
              ),
            ],
          ),
        ),
        if (tx.txType != 'REVERSAL' && !tx.isReversed)
          TextButton(onPressed: onReverse, child: const Text('冲正'))
        else
          StatusBadge(
            text: tx.isReversed ? '已冲正' : '冲正单',
            bg: AppColors.softTrack,
            fg: AppColors.inkMuted,
          ),
      ],
    );
  }
}


class _PointsRateDialog extends StatefulWidget {
  const _PointsRateDialog({required this.currentRateMinor});

  final int currentRateMinor;

  @override
  State<_PointsRateDialog> createState() => _PointsRateDialogState();
}

class _PointsRateDialogState extends State<_PointsRateDialog> {
  late final TextEditingController _rateCtrl;
  String? _error;

  @override
  void initState() {
    super.initState();
    _rateCtrl = TextEditingController(
      text: (widget.currentRateMinor / 100.0).toStringAsFixed(2),
    );
  }

  @override
  void dispose() {
    _rateCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppColors.creamCard,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      title: const Text('设置积分兑换比例'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('1 积分可兑换人民币（元）：', style: TextStyle(fontSize: 13, color: AppColors.inkMuted)),
            const SizedBox(height: 8),
            TextField(
              controller: _rateCtrl,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                prefixText: '¥ ',
                hintText: '如 1.00 / 0.50 / 2.00',
                errorText: _error,
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              children: ['0.50', '1.00', '2.00', '5.00'].map((preset) {
                return ActionChip(
                  label: Text('¥$preset'),
                  backgroundColor: AppColors.cashBg,
                  onPressed: () => setState(() {
                    _rateCtrl.text = preset;
                    _error = null;
                  }),
                );
              }).toList(),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('取消')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppColors.parentSlate),
          onPressed: () {
            final minor = MoneyMath.parseMajorToMinor(_rateCtrl.text);
            if (minor == null || minor <= 0) {
              setState(() => _error = '请输入大于 0 的金额（最多两位小数）');
              return;
            }
            Navigator.of(context).pop(minor);
          },
          child: const Text('保存比例'),
        ),
      ],
    );
  }
}

class _AddPointsResult {
  const _AddPointsResult({
    required this.childId,
    required this.points,
    required this.category,
    required this.note,
  });

  final int childId;
  final int points;
  final String category;
  final String? note;
}

class _AddPointsDialog extends StatefulWidget {
  const _AddPointsDialog({required this.children, required this.initialChildId});

  final List<ChildProfile> children;
  final int initialChildId;

  @override
  State<_AddPointsDialog> createState() => _AddPointsDialogState();
}

class _AddPointsDialogState extends State<_AddPointsDialog> {
  late int _childId;
  String _category = 'CHORE';
  final _pointsCtrl = TextEditingController(text: '2');
  final _noteCtrl = TextEditingController();
  String? _error;

  static const _categories = [
    'CHORE',
    'HOMEWORK',
    'GOOD_GRADE',
    'TEACHER_PRAISE',
    'OTHER',
  ];

  @override
  void initState() {
    super.initState();
    _childId = widget.initialChildId;
  }

  @override
  void dispose() {
    _pointsCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppColors.creamCard,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      title: const Text('发放奖励积分'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            DropdownButtonFormField<int>(
              value: _childId,
              decoration: const InputDecoration(labelText: '选择孩子'),
              items: widget.children
                  .map((c) => DropdownMenuItem(value: c.id, child: Text('${c.avatarEmoji} ${c.name}')))
                  .toList(),
              onChanged: (v) {
                if (v != null) setState(() => _childId = v);
              },
            ),
            const SizedBox(height: 12),
            const Text('奖励原因', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: _categories.map((cat) {
                final sel = _category == cat;
                return ChoiceChip(
                  label: Text('${PointsLedgerItem.categoryEmojiOf(cat)} ${PointsLedgerItem.categoryLabelOf(cat)}'),
                  selected: sel,
                  selectedColor: AppColors.cashBg,
                  onSelected: (_) => setState(() => _category = cat),
                );
              }).toList(),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _pointsCtrl,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(labelText: '积分数', errorText: _error),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [1, 2, 5, 10].map((val) {
                return ActionChip(
                  label: Text('+$val'),
                  backgroundColor: AppColors.goalBg,
                  onPressed: () => setState(() {
                    _pointsCtrl.text = val.toString();
                    _error = null;
                  }),
                );
              }).toList(),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _noteCtrl,
              decoration: const InputDecoration(hintText: '备注（如：帮收拾玩具、数学单元满分）'),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('取消')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppColors.coralMid),
          onPressed: () {
            final pts = int.tryParse(_pointsCtrl.text.trim());
            if (pts == null || pts <= 0) {
              setState(() => _error = '请输入大于 0 的整数积分');
              return;
            }
            Navigator.of(context).pop(
              _AddPointsResult(
                childId: _childId,
                points: pts,
                category: _category,
                note: _noteCtrl.text.trim().isEmpty ? null : _noteCtrl.text.trim(),
              ),
            );
          },
          child: const Text('确认发放'),
        ),
      ],
    );
  }
}

class _RedeemPointsResult {
  const _RedeemPointsResult({
    required this.childId,
    required this.points,
    required this.accountId,
    this.note,
  });

  final int childId;
  final int points;
  final int accountId;
  final String? note;
}

class _RedeemPointsDialog extends StatefulWidget {
  const _RedeemPointsDialog({
    required this.overviews,
    required this.accountsByChild,
    required this.pointsRateMinor,
    required this.initialChildId,
  });

  final List<ChildOverview> overviews;
  final Map<int, List<AccountInfo>> accountsByChild;
  final int pointsRateMinor;
  final int initialChildId;

  @override
  State<_RedeemPointsDialog> createState() => _RedeemPointsDialogState();
}

class _RedeemPointsDialogState extends State<_RedeemPointsDialog> {
  late int _childId;
  int? _accountId;
  final _pointsCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  String? _error;

  ChildOverview get _currentOverview => widget.overviews.firstWhere(
        (e) => e.child.id == _childId,
        orElse: () => widget.overviews.first,
      );

  List<AccountInfo> get _currentAccounts => widget.accountsByChild[_childId] ?? const [];

  @override
  void initState() {
    super.initState();
    _childId = widget.initialChildId;
    final accts = _currentAccounts;
    _accountId = accts.isNotEmpty ? accts.first.id : null;
  }

  @override
  void dispose() {
    _pointsCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bal = _currentOverview.pointsBalance;
    final typedPts = int.tryParse(_pointsCtrl.text.trim()) ?? 0;
    final previewCash = typedPts > 0 ? typedPts * widget.pointsRateMinor : 0;

    return AlertDialog(
      backgroundColor: AppColors.creamCard,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      title: const Text('积分兑换现金'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            DropdownButtonFormField<int>(
              value: _childId,
              decoration: const InputDecoration(labelText: '选择孩子'),
              items: widget.overviews
                  .map((ov) => DropdownMenuItem(
                        value: ov.child.id,
                        child: Text('${ov.child.avatarEmoji} ${ov.child.name}（可用 ${ov.pointsBalance} 积分）'),
                      ))
                  .toList(),
              onChanged: (v) {
                if (v == null) return;
                setState(() {
                  _childId = v;
                  final accts = _currentAccounts;
                  _accountId = accts.isNotEmpty ? accts.first.id : null;
                  _error = null;
                });
              },
            ),
            const SizedBox(height: 10),
            Text(
              '当前可用：$bal 积分 · 比例 1 积分 = ${MoneyMath.formatMinor(widget.pointsRateMinor)}',
              style: const TextStyle(fontSize: 12, color: AppColors.pendingInk, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _pointsCtrl,
              keyboardType: TextInputType.number,
              onChanged: (_) => setState(() => _error = null),
              decoration: InputDecoration(
                labelText: '兑换积分数',
                hintText: '最多 $bal 积分',
                errorText: _error,
              ),
            ),
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: AppColors.goalBg,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                '折合入账现金：${MoneyMath.formatMinor(previewCash)}',
                style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: AppColors.growTeal),
              ),
            ),
            const SizedBox(height: 10),
            if (_currentAccounts.isNotEmpty)
              DropdownButtonFormField<int>(
                value: _accountId,
                decoration: const InputDecoration(labelText: '入账现金账户'),
                items: _currentAccounts
                    .map((a) => DropdownMenuItem(value: a.id, child: Text(a.name)))
                    .toList(),
                onChanged: (v) => setState(() => _accountId = v),
              ),
            const SizedBox(height: 10),
            TextField(
              controller: _noteCtrl,
              decoration: const InputDecoration(hintText: '可选备注'),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('取消')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppColors.parentSlate),
          onPressed: () {
            final pts = int.tryParse(_pointsCtrl.text.trim());
            if (pts == null || pts <= 0) {
              setState(() => _error = '请输入大于 0 的整数积分');
              return;
            }
            if (pts > bal) {
              setState(() => _error = '超过当前可用积分（$bal）');
              return;
            }
            if (_accountId == null) {
              setState(() => _error = '未找到可用现金账户');
              return;
            }
            Navigator.of(context).pop(
              _RedeemPointsResult(
                childId: _childId,
                points: pts,
                accountId: _accountId!,
                note: _noteCtrl.text.trim().isEmpty ? null : _noteCtrl.text.trim(),
              ),
            );
          },
          child: const Text('确认兑换并入账'),
        ),
      ],
    );
  }
}


class _PenaltyPointsResult {
  const _PenaltyPointsResult({
    required this.childId,
    required this.points,
    required this.reasonTag,
    this.note,
  });

  final int childId;
  final int points;
  final String reasonTag;
  final String? note;
}

class _PenaltyPointsDialog extends StatefulWidget {
  const _PenaltyPointsDialog({
    required this.overviews,
    required this.initialChildId,
  });

  final List<ChildOverview> overviews;
  final int initialChildId;

  @override
  State<_PenaltyPointsDialog> createState() => _PenaltyPointsDialogState();
}

class _PenaltyPointsDialogState extends State<_PenaltyPointsDialog> {
  late int _childId;
  String _reasonTag = '拖延作业';
  final _penaltyCtrl = TextEditingController(text: '1');
  final _penaltyNoteCtrl = TextEditingController();
  String? _error;

  static const _reasons = [
    '拖延作业',
    '不按时睡觉',
    '乱发脾气',
    '浪费食物',
    '其他',
  ];

  ChildOverview get _currentOverview => widget.overviews.firstWhere(
        (e) => e.child.id == _childId,
        orElse: () => widget.overviews.first,
      );

  @override
  void initState() {
    super.initState();
    _childId = widget.initialChildId;
  }

  @override
  void dispose() {
    _penaltyCtrl.dispose();
    _penaltyNoteCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bal = _currentOverview.pointsBalance;
    return AlertDialog(
      backgroundColor: AppColors.creamCard,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      title: const Text('约定扣积分'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            DropdownButtonFormField<int>(
              value: _childId,
              decoration: const InputDecoration(labelText: '选择孩子'),
              items: widget.overviews
                  .map((ov) => DropdownMenuItem(
                        value: ov.child.id,
                        child: Text('${ov.child.avatarEmoji} ${ov.child.name}（可用 ${ov.pointsBalance} 积分）'),
                      ))
                  .toList(),
              onChanged: (v) {
                if (v == null) return;
                setState(() {
                  _childId = v;
                  _error = null;
                });
              },
            ),
            const SizedBox(height: 8),
            Text(
              '最多可扣 $bal 分（最多扣到 0，不会扣成负数）',
              style: const TextStyle(fontSize: 11.8, color: Color(0xFFA05B52), fontWeight: FontWeight.w500),
            ),
            const SizedBox(height: 10),
            const Text('常见原因', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: _reasons.map((r) {
                final sel = _reasonTag == r;
                return ChoiceChip(
                  label: Text(r),
                  selected: sel,
                  selectedColor: const Color(0xFFFCEEEB),
                  onSelected: (_) => setState(() => _reasonTag = r),
                );
              }).toList(),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _penaltyCtrl,
              keyboardType: TextInputType.number,
              onChanged: (_) => setState(() => _error = null),
              decoration: InputDecoration(
                labelText: '扣分数值（正整数）',
                prefixText: '- ',
                errorText: _error,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [1, 2, 5, 10].map((val) {
                return ActionChip(
                  label: Text('-$val'),
                  backgroundColor: const Color(0xFFFCEEEB),
                  onPressed: () => setState(() {
                    _penaltyCtrl.text = val.toString();
                    _error = null;
                  }),
                );
              }).toList(),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _penaltyNoteCtrl,
              decoration: const InputDecoration(hintText: '温和备注（如：下次记得早点睡哦）'),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('取消')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: const Color(0xFFB56B5E)),
          onPressed: () {
            final pts = int.tryParse(_penaltyCtrl.text.trim());
            if (pts == null || pts <= 0) {
              setState(() => _error = '请输入大于 0 的整数');
              return;
            }
            if (pts > bal) {
              setState(() => _error = '最多可扣 $bal 分');
              return;
            }
            Navigator.of(context).pop(
              _PenaltyPointsResult(
                childId: _childId,
                points: pts,
                reasonTag: _reasonTag,
                note: _penaltyNoteCtrl.text.trim().isEmpty ? null : _penaltyNoteCtrl.text.trim(),
              ),
            );
          },
          child: const Text('确认扣分'),
        ),
      ],
    );
  }
}


/// 家长端礼物目录管理底部弹层
class _GiftManageSheet extends StatefulWidget {
  const _GiftManageSheet({
    required this.repository,
    required this.onChanged,
  });

  final LedgerRepository repository;
  final Future<void> Function() onChanged;

  @override
  State<_GiftManageSheet> createState() => _GiftManageSheetState();
}

class _GiftManageSheetState extends State<_GiftManageSheet> {
  List<GiftItem> _gifts = [];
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
      final list = await widget.repository.listGifts(activeOnly: false);
      if (!mounted) return;
      setState(() {
        _gifts = list;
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

  Future<void> _showEditDialog({GiftItem? existing}) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final emojiCtrl = TextEditingController(text: existing?.emoji ?? '🎁');
    final descCtrl = TextEditingController(text: existing?.description ?? '');
    final pointsCtrl = TextEditingController(
      text: existing != null && existing.pointsCost > 0 ? existing.pointsCost.toString() : '',
    );
    final cashCtrl = TextEditingController(
      text: existing != null && existing.cashMinorCost > 0
          ? (existing.cashMinorCost / 100.0).toStringAsFixed(2)
          : '',
    );
    final stockCtrl = TextEditingController(
      text: existing == null
          ? '-1'
          : (existing.isUnlimited ? '-1' : existing.stock.toString()),
    );
    var isActive = existing?.isActive ?? true;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(existing == null ? '添加礼物' : '编辑礼物'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: '名称'),
                ),
                TextField(
                  controller: emojiCtrl,
                  decoration: const InputDecoration(labelText: '表情（如 🍦）'),
                ),
                TextField(
                  controller: descCtrl,
                  decoration: const InputDecoration(labelText: '说明（可选）'),
                  maxLines: 2,
                ),
                TextField(
                  controller: pointsCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: '积分价格（0=不扣积分；与现金可同时填）',
                  ),
                ),
                TextField(
                  controller: cashCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: '现金价格（元，0=不扣现金；与积分可同时填）',
                  ),
                ),
                TextField(
                  controller: stockCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: '库存（-1 表示不限量）'),
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('上架中'),
                  value: isActive,
                  onChanged: (v) => setLocal(() => isActive = v),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('保存')),
          ],
        ),
      ),
    );

    if (ok != true) return;

    final name = nameCtrl.text.trim();
    if (name.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('名称不能为空')));
      }
      return;
    }
    final points = int.tryParse(pointsCtrl.text.trim()) ?? 0;
    final cashYuan = double.tryParse(cashCtrl.text.trim()) ?? 0;
    final cashMinor = (cashYuan * 100).round();
    final stock = int.tryParse(stockCtrl.text.trim()) ?? -1;

    try {
      if (existing == null) {
        await widget.repository.addGift(
          name: name,
          emoji: emojiCtrl.text.trim().isEmpty ? '🎁' : emojiCtrl.text.trim(),
          description: descCtrl.text.trim().isEmpty ? null : descCtrl.text.trim(),
          pointsCost: points,
          cashMinorCost: cashMinor,
          stock: stock,
        );
      } else {
        await widget.repository.updateGift(
          giftId: existing.id,
          name: name,
          emoji: emojiCtrl.text.trim().isEmpty ? '🎁' : emojiCtrl.text.trim(),
          description: descCtrl.text.trim(),
          pointsCost: points,
          cashMinorCost: cashMinor,
          stock: stock,
          isActive: isActive,
        );
      }
      await _reload();
      await widget.onChanged();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(existing == null ? '已添加礼物' : '已更新礼物')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('保存失败：$e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).viewInsets.bottom;
    return Container(
      constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.82),
      decoration: const BoxDecoration(
        color: AppColors.creamCard,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: EdgeInsets.fromLTRB(16, 12, 16, 16 + bottom),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: AppColors.softTrack,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              const Expanded(
                child: Text('礼物目录', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
              ),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.coralMid,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  visualDensity: VisualDensity.compact,
                ),
                onPressed: () => _showEditDialog(),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('添加'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                    ? Center(child: Text(_error!))
                    : _gifts.isEmpty
                        ? const Center(child: Text('还没有礼物，点右上角添加'))
                        : ListView.separated(
                            itemCount: _gifts.length,
                            separatorBuilder: (_, __) => const SizedBox(height: 8),
                            itemBuilder: (_, i) {
                              final g = _gifts[i];
                              return SoftCard(
                                radius: 16,
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                onTap: () => _showEditDialog(existing: g),
                                child: Row(
                                  children: [
                                    Text(g.emoji, style: const TextStyle(fontSize: 22)),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Expanded(
                                                child: Text(
                                                  g.name,
                                                  style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700),
                                                ),
                                              ),
                                              if (!g.isActive)
                                                const StatusBadge(
                                                  text: '已下架',
                                                  bg: Color(0xFFECEFF4),
                                                  fg: AppColors.inkMuted,
                                                ),
                                            ],
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            '${g.costLabel}${g.isUnlimited ? '' : ' · 库存 ${g.stock}'}',
                                            style: const TextStyle(fontSize: 12, color: AppColors.inkMuted),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const Icon(Icons.edit_rounded, size: 18, color: AppColors.inkMuted),
                                  ],
                                ),
                              );
                            },
                          ),
          ),
        ],
      ),
    );
  }
}


class _FixAssetTypeResult {
  const _FixAssetTypeResult({
    required this.assetId,
    required this.symbol,
    required this.newType,
  });

  final int assetId;
  final String symbol;
  final String newType;
}

/// 家长端：把误标成 ETF 的股票改回股票，或反过来
class _FixAssetTypeDialog extends StatefulWidget {
  const _FixAssetTypeDialog({required this.assets});

  final List<AssetInfo> assets;

  @override
  State<_FixAssetTypeDialog> createState() => _FixAssetTypeDialogState();
}

class _FixAssetTypeDialogState extends State<_FixAssetTypeDialog> {
  late int _selectedId;
  late String _newType;

  @override
  void initState() {
    super.initState();
    _selectedId = widget.assets.first.id;
    _syncTypeFromSelection();
  }

  void _syncTypeFromSelection() {
    final a = widget.assets.firstWhere((e) => e.id == _selectedId);
    // 默认切到另一类，方便一键修正
    _newType = a.assetType == 'ETF' ? 'STOCK' : 'ETF';
  }

  AssetInfo get _current => widget.assets.firstWhere((e) => e.id == _selectedId);

  @override
  Widget build(BuildContext context) {
    final cur = _current;
    final curLabel = cur.assetType == 'ETF' ? 'ETF' : '股票';
    final newLabel = _newType == 'ETF' ? 'ETF' : '股票';

    return AlertDialog(
      backgroundColor: AppColors.creamCard,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      title: const Text('修正股票 / ETF 类型'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              '仅修改分类（影响花园里「股票小树 / ETF 果篮」归类），不改持仓数量、成本与流水。',
              style: TextStyle(fontSize: 12.5, color: AppColors.inkMuted, height: 1.4),
            ),
            const SizedBox(height: 14),
            DropdownButtonFormField<int>(
              value: _selectedId,
              decoration: const InputDecoration(labelText: '选择标的'),
              items: [
                for (final a in widget.assets)
                  DropdownMenuItem(
                    value: a.id,
                    child: Text(
                      '${a.symbol} · ${a.name}（${a.assetType == 'ETF' ? 'ETF' : '股票'}）',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (id) {
                if (id == null) return;
                setState(() {
                  _selectedId = id;
                  _syncTypeFromSelection();
                });
              },
            ),
            const SizedBox(height: 12),
            Text(
              '当前类型：$curLabel',
              style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 10),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'STOCK', label: Text('改为股票'), icon: Icon(Icons.park_rounded, size: 16)),
                ButtonSegment(value: 'ETF', label: Text('改为 ETF'), icon: Icon(Icons.shopping_basket_rounded, size: 16)),
              ],
              selected: {_newType},
              onSelectionChanged: (s) => setState(() => _newType = s.first),
            ),
            if (_newType == cur.assetType) ...[
              const SizedBox(height: 10),
              Text(
                '已与当前类型相同，无需修改。',
                style: TextStyle(fontSize: 12.5, color: AppColors.inkMuted),
              ),
            ] else ...[
              const SizedBox(height: 10),
              Text(
                '将把 ${cur.symbol} 从「$curLabel」改为「$newLabel」。',
                style: const TextStyle(fontSize: 12.5, color: AppColors.growTeal, fontWeight: FontWeight.w600),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
        FilledButton(
          onPressed: _newType == cur.assetType
              ? null
              : () {
                  Navigator.pop(
                    context,
                    _FixAssetTypeResult(
                      assetId: cur.id,
                      symbol: cur.symbol,
                      newType: _newType,
                    ),
                  );
                },
          child: const Text('确认修正'),
        ),
      ],
    );
  }
}
