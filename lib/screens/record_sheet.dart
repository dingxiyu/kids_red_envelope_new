import 'package:flutter/material.dart';
import '../data/ledger_repository.dart';
import '../models/ledger_models.dart';
import '../theme/app_theme.dart';
import '../widgets/warm_cards.dart';

/// 点击底部悬浮 `+` 按钮打开的极简卡片式“记一笔红包/支出”弹层
class RecordSheet extends StatefulWidget {
  const RecordSheet({
    super.key,
    required this.repository,
    required this.children,
    required this.initialChildId,
    required this.onSaved,
  });

  final LedgerRepository repository;
  final List<ChildProfile> children;
  final int initialChildId;
  final Future<void> Function() onSaved;

  @override
  State<RecordSheet> createState() => _RecordSheetState();
}

class _RecordSheetState extends State<RecordSheet> {
  final _amountCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  late int _childId;
  String _txType = 'RED_ENVELOPE';
  String _occasion = '春节压岁钱';
  List<AccountInfo> _accounts = const [];
  List<SourceTag> _sources = const [];
  int? _accountId;
  int? _sourceId;
  bool _saving = false;

  static const _occasions = ['春节压岁钱', '生日红包', '满分奖励', '平时零花'];

  @override
  void initState() {
    super.initState();
    _childId = widget.initialChildId;
    _loadRefs();
  }

  Future<void> _loadRefs() async {
    final accounts = await widget.repository.listAccounts(_childId);
    final sources = await widget.repository.listSources();
    if (!mounted) return;
    setState(() {
      _accounts = accounts;
      _sources = sources;
      _accountId = accounts.isNotEmpty ? accounts.first.id : null;
      _sourceId ??= sources.isNotEmpty ? sources.first.id : null;
    });
  }

  Future<void> _submit() async {
    final minor = MoneyMath.parseMajorToMinor(_amountCtrl.text);
    if (minor == null || minor <= 0 || _accountId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请输入大于 0 的金额（最多两位小数）')),
      );
      return;
    }
    setState(() => _saving = true);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final onSaved = widget.onSaved;
    try {
      final note = _noteCtrl.text.trim().isEmpty
          ? (_txType == 'RED_ENVELOPE' ? _occasion : '零花心愿支出')
          : '$_occasion · ${_noteCtrl.text.trim()}';
      await widget.repository.recordRedEnvelope(
        childId: _childId,
        accountId: _accountId!,
        amountMinor: minor,
        txType: _txType,
        sourceId: _txType == 'RED_ENVELOPE' ? _sourceId : null,
        stickerOrNote: note,
        requireParentApproval: true,
      );
      if (!mounted) return;
      // 先关闭弹层，再在下一帧刷新外层并弹 SnackBar，避免退场动画与外层 setState 冲突
      navigator.pop();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        onSaved();
        messenger.showSnackBar(
          const SnackBar(content: Text('已提交到家长代管台「待确认事项」')),
        );
      });
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        messenger.showSnackBar(SnackBar(content: Text('保存失败：$e')));
      }
    }
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    return Container(
      padding: EdgeInsets.fromLTRB(16, 12, 16, 20 + bottomInset),
      decoration: const BoxDecoration(
        color: AppColors.outerBg,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(color: AppColors.dashLine, borderRadius: BorderRadius.circular(999)),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('记一笔小金库', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'RED_ENVELOPE', label: Text('收红包')),
                    ButtonSegment(value: 'EXPENSE', label: Text('零花')),
                  ],
                  selected: {_txType},
                  onSelectionChanged: (s) => setState(() => _txType = s.first),
                ),
              ],
            ),
            const SizedBox(height: 12),
            SoftCard(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: TextField(
                controller: _amountCtrl,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w700, color: AppColors.inkSlate),
                decoration: const InputDecoration(
                  fillColor: AppColors.creamCard,
                  prefixText: '¥ ',
                  prefixStyle: TextStyle(fontSize: 24, fontWeight: FontWeight.w600, color: AppColors.coralStart),
                  hintText: '0.00',
                ),
              ),
            ),
            const SizedBox(height: 12),
            const Text('记在谁的账本', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.inkMuted)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: widget.children.map((c) {
                final sel = c.id == _childId;
                return ChoiceChip(
                  label: Text('${c.avatarEmoji} ${c.name}'),
                  selected: sel,
                  selectedColor: AppColors.cashBg,
                  onSelected: (_) {
                    setState(() => _childId = c.id);
                    _loadRefs();
                  },
                );
              }).toList(),
            ),
            if (_txType == 'RED_ENVELOPE') ...[
              const SizedBox(height: 10),
              const Text('谁给的祝福', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.inkMuted)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: _sources.map((s) {
                  return ChoiceChip(
                    label: Text(s.name),
                    selected: s.id == _sourceId,
                    selectedColor: AppColors.stockBg,
                    onSelected: (_) => setState(() => _sourceId = s.id),
                  );
                }).toList(),
              ),
              const SizedBox(height: 10),
              const Text('场合', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.inkMuted)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: _occasions.map((o) {
                  return ChoiceChip(
                    label: Text(o),
                    selected: o == _occasion,
                    selectedColor: AppColors.etfBg,
                    onSelected: (_) => setState(() => _occasion = o),
                  );
                }).toList(),
              ),
            ],
            if (_accounts.isNotEmpty) ...[
              const SizedBox(height: 10),
              const Text('目标口袋', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.inkMuted)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: _accounts.map((a) {
                  return ChoiceChip(
                    label: Text(a.name),
                    selected: a.id == _accountId,
                    selectedColor: AppColors.goalBg,
                    onSelected: (_) => setState(() => _accountId = a.id),
                  );
                }).toList(),
              ),
            ],
            const SizedBox(height: 10),
            TextField(
              controller: _noteCtrl,
              decoration: const InputDecoration(
                fillColor: AppColors.creamCard,
                hintText: '祝福备注（如：新年快乐，天天开心）',
              ),
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.coralStart,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                ),
                onPressed: _saving ? null : _submit,
                child: Text(_saving ? '提交中…' : '提交待家长确认'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
