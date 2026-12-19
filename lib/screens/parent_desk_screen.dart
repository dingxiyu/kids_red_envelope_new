import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../data/ledger_repository.dart';
import '../models/ledger_models.dart';
import '../theme/app_theme.dart';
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
    await widget.onChanged();
    await _loadLists();
  }

  Future<void> _reverse(LedgerTxItem tx) async {
    final ctrl = TextEditingController(text: '录入有误，冲正留痕');
    final reason = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.creamCard,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: Text('冲正 [${tx.childName}] #${tx.id}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('已确认流水禁止硬删除，将插入一条反向冲正单并保留原始留痕。'),
            const SizedBox(height: 10),
            TextField(controller: ctrl, decoration: const InputDecoration(hintText: '填写冲正原因')),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.parentSlate),
            onPressed: () => Navigator.pop(ctx, ctrl.text),
            child: const Text('确认冲正'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (reason == null) return;
    await widget.repository.reverseTransaction(originalTxId: tx.id, reason: reason, operatorName: '家长');
    await widget.onChanged();
    await _loadLists();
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
        builder: (ctx) => AlertDialog(
          backgroundColor: AppColors.creamCard,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          title: const Text('确认覆盖恢复备份？'),
          content: Text(
            '备份时间：$exportedText\n'
            '包含数据：\n'
            '• 孩子账号：${preview.childrenCount} 个\n'
            '• 账务流水：${preview.txCount} 条\n'
            '• 现金/股票/ETF 标的：${preview.assetCount} 个\n'
            '• 心愿目标：${preview.goalCount} 个\n\n'
            '恢复将覆盖当前手机上的全部本地数据，并在同一事务内自动重建防硬删双触发器。',
            style: const TextStyle(fontSize: 14, height: 1.5, color: AppColors.inkSlate),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: AppColors.parentSlate),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('确认恢复'),
            ),
          ],
        ),
      );
      if (confirmed != true) return;

      await widget.repository.importBackupJson(rawJson);
      if (!mounted) return;
      setState(() => _filterChildId = null);
      await widget.onChanged();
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
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.creamCard,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: const Text('清空演示数据？'),
        content: const Text(
          '此操作会清空所有示例孩子账号、账户、流水、持仓、估值与心愿记录，仅保留基础亲友标签和人民币（CNY）现金字典。\n\n清空后无法恢复，但防硬删双触发器会自动重建，继续保护后续真实账本。',
          style: TextStyle(fontSize: 14, height: 1.5, color: AppColors.inkSlate),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFC52824)),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('确认清空'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await widget.repository.clearDemoData();
    if (!mounted) return;
    setState(() => _filterChildId = null);
    await widget.onChanged();
    await _loadLists();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('已清空演示数据，可点击「添加孩子」开始真实记账')),
    );
  }

  Future<void> _showAddAssetDialog() async {
    final symbolCtrl = TextEditingController();
    final nameCtrl = TextEditingController();
    var assetType = 'ETF';
    var market = 'CN_A';
    var currency = 'CNY';

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          backgroundColor: AppColors.creamCard,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          title: const Text('新增股票 / ETF 标的'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'ETF', label: Text('ETF')),
                    ButtonSegment(value: 'STOCK', label: Text('股票')),
                  ],
                  selected: {assetType},
                  onSelectionChanged: (s) => setLocal(() => assetType = s.first),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: symbolCtrl,
                  textCapitalization: TextCapitalization.characters,
                  decoration: const InputDecoration(labelText: '代码（如 510300 / AAPL / 00700）'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: '名称（如 沪深300ETF / 苹果）'),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  value: market,
                  decoration: const InputDecoration(labelText: '市场'),
                  items: const [
                    DropdownMenuItem(value: 'CN_A', child: Text('CN_A（A股）')),
                    DropdownMenuItem(value: 'HK', child: Text('HK（港股）')),
                    DropdownMenuItem(value: 'US', child: Text('US（美股）')),
                  ],
                  onChanged: (v) {
                    setLocal(() {
                      market = v ?? 'CN_A';
                      if (market == 'CN_A') currency = 'CNY';
                      if (market == 'HK') currency = 'HKD';
                      if (market == 'US') currency = 'USD';
                    });
                  },
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  value: currency,
                  decoration: const InputDecoration(labelText: '币种'),
                  items: const [
                    DropdownMenuItem(value: 'CNY', child: Text('CNY（人民币）')),
                    DropdownMenuItem(value: 'HKD', child: Text('HKD（港币）')),
                    DropdownMenuItem(value: 'USD', child: Text('USD（美元）')),
                  ],
                  onChanged: (v) => setLocal(() => currency = v ?? currency),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: AppColors.parentSlate),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('保存标的'),
            ),
          ],
        ),
      ),
    );

    if (ok == true && symbolCtrl.text.trim().isNotEmpty && nameCtrl.text.trim().isNotEmpty) {
      await widget.repository.addAsset(
        symbol: symbolCtrl.text.trim(),
        name: nameCtrl.text.trim(),
        assetType: assetType,
        market: market,
        currency: currency,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('已添加标的：${symbolCtrl.text.trim().toUpperCase()} · ${nameCtrl.text.trim()}')),
        );
      }
    }
    symbolCtrl.dispose();
    nameCtrl.dispose();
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

    var selectedChildId = _filterChildId ?? children.first.id;
    var selectedAssetId = assets.first.id;
    var mode = 'BUY';
    final qtyCtrl = TextEditingController(text: '100');
    final priceCtrl = TextEditingController(text: '4.10');
    final amountCtrl = TextEditingController(text: '20');

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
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
                    ButtonSegment(value: 'PRICE', label: Text('收盘价')),
                  ],
                  selected: {mode},
                  onSelectionChanged: (s) => setLocal(() => mode = s.first),
                ),
                const SizedBox(height: 10),
                if (mode != 'PRICE')
                  DropdownButtonFormField<int>(
                    value: selectedChildId,
                    decoration: const InputDecoration(labelText: '归属孩子'),
                    items: children.map((c) => DropdownMenuItem(value: c.id, child: Text('${c.avatarEmoji} ${c.name}'))).toList(),
                    onChanged: (v) => setLocal(() => selectedChildId = v ?? selectedChildId),
                  ),
                const SizedBox(height: 8),
                DropdownButtonFormField<int>(
                  value: selectedAssetId,
                  decoration: const InputDecoration(labelText: '标的（代码 · 名称）'),
                  items: assets.map((a) => DropdownMenuItem(value: a.id, child: Text(a.displayLabel))).toList(),
                  onChanged: (v) => setLocal(() => selectedAssetId = v ?? selectedAssetId),
                ),
                const SizedBox(height: 8),
                if (mode == 'BUY') ...[
                  TextField(controller: qtyCtrl, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: '成交份数')),
                  const SizedBox(height: 8),
                  TextField(controller: priceCtrl, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: '成交单价（元）')),
                ] else if (mode == 'DIVIDEND') ...[
                  TextField(controller: amountCtrl, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: '分红金额（元）')),
                ] else ...[
                  TextField(controller: priceCtrl, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: '最新收盘价（元）')),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: AppColors.parentSlate),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );

    if (ok == true) {
      final asset = assets.firstWhere((a) => a.id == selectedAssetId);
      if (mode == 'PRICE') {
        final pScaled = MoneyMath.parsePriceScaled(priceCtrl.text);
        if (pScaled != null) {
          await widget.repository.upsertAssetPrice(assetId: selectedAssetId, priceScaled: pScaled, currency: asset.currency);
        }
      } else {
        final accounts = await widget.repository.listAccounts(selectedChildId);
        final broker = accounts.firstWhere((a) => a.accountType == 'BROKERAGE', orElse: () => accounts.first);
        if (mode == 'BUY') {
          final qty = MoneyMath.parseQtyScaled(qtyCtrl.text);
          final price = MoneyMath.parsePriceScaled(priceCtrl.text);
          if (qty != null && price != null) {
            await widget.repository.recordTrade(
              childId: selectedChildId,
              brokerageAccountId: broker.id,
              assetId: selectedAssetId,
              isBuy: true,
              qtyScaled: qty,
              priceScaled: price,
              currency: asset.currency,
              note: asset.displayLabel,
            );
          }
        } else {
          final div = MoneyMath.parseMajorToMinor(amountCtrl.text);
          if (div != null && div > 0) {
            await widget.repository.recordDividend(
              childId: selectedChildId,
              accountId: broker.id,
              assetId: selectedAssetId,
              amountMinor: div,
              currency: asset.currency,
              note: '${asset.displayLabel} 分红',
            );
          }
        }
      }
      await widget.onChanged();
      await _loadLists();
    }
    qtyCtrl.dispose();
    priceCtrl.dispose();
    amountCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fam = widget.familyOverview;
    final filteredTotal = _filterChildId == null
        ? fam.totalFamilyAssetsMinor
        : fam.childrenOverviews
            .where((e) => e.child.id == _filterChildId)
            .fold<int>(0, (s, e) => s + e.totalAssetsMinor);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            gradient: AppColors.parentHeroGradient,
            borderRadius: BorderRadius.circular(24),
            boxShadow: AppColors.softShadow,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    _filterChildId == null ? '家庭代管总资产' : '当前筛选孩子资产',
                    style: const TextStyle(color: Color(0xCCFFF9F2), fontSize: 13),
                  ),
                  Text(
                    '${fam.childrenOverviews.length} 个孩子账户',
                    style: const TextStyle(color: Color(0xCCFFF9F2), fontSize: 12),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                MoneyMath.formatMinor(filteredTotal),
                style: const TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.w700),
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
                    onPressed: widget.onAddChild,
                    icon: const Icon(Icons.person_add_alt_1_rounded, size: 16),
                    label: const Text('添加孩子'),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (fam.childrenOverviews.isNotEmpty) ...[
          SingleChildScrollView(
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
          const SizedBox(height: 12),
        ],
        SoftCard(
          color: AppColors.pendingBg,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '待确认事项（${_pending.length}）',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: AppColors.pendingInk),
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
        SoftCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('备份与演示数据', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              const Text(
                '导出全部 9 张本地表为 JSON 备份，换手机后可选择文件一键恢复；恢复与清空均会自动重建防硬删双触发器。',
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
