import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:sqflite/sqflite.dart';

import '../data/app_database.dart';
import '../theme/app_theme.dart';

/// 家长代管台密码门。
///
/// 密码哈希与提示语存放在 `app_settings` 表中：
///   - `parent_password_hash`  首次进入时设置，之后每次校验
///   - `parent_password_hint`  可选，忘记密码时展示
///
/// 首次进入（哈希为空）自动切换到「设置密码」模式；已设置过则走「输入密码」。
class ParentGate extends StatefulWidget {
  /// 单一构造函数：[title] / [confirmLabel] 可覆盖，未提供时取默认值（非空）。
  const ParentGate({
    super.key,
    required this.onUnlocked,
    String? title,
    String? confirmLabel,
  })  : title = title ?? '家长代管台',
        confirmLabel = confirmLabel ?? '进入';

  /// 弹出密码门；返回 true 表示校验通过。
  static Future<bool> verify(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => ParentGate(
        onUnlocked: () => Navigator.of(context).pop(true),
      ),
    );
    return ok ?? false;
  }

  static const String hashKey = 'parent_password_hash';
  static const String hintKey = 'parent_password_hint';

  static String hashPin(String pin) =>
      sha256.convert(utf8.encode('kids_red_envelope::$pin')).toString();

  static Future<String?> readSetting(String key) async {
    final db = await AppDatabase.instance.database;
    final rows = await db.query(
      'app_settings',
      columns: ['value'],
      where: 'key = ?',
      whereArgs: [key],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first['value'] as String?;
  }

  static Future<void> writeSetting(String key, String value) async {
    final db = await AppDatabase.instance.database;
    await db.insert(
      'app_settings',
      {'key': key, 'value': value},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// 修改密码弹窗：校验旧密码 -> 设置新密码（含密保提示）。成功返回 true。
  static Future<bool> changePasswordDialog(BuildContext context) async {
    final oldHash = await readSetting(hashKey);
    if (oldHash != null && oldHash.isNotEmpty) {
      final verified = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => ParentGate(
          title: '验证旧密码',
          confirmLabel: '下一步',
          onUnlocked: () => Navigator.of(context).pop(true),
        ),
      );
      if (verified != true) return false;
    }
    if (!context.mounted) return false;
    return _NewPasswordForm.show(context);
  }

  final String title;
  final String confirmLabel;
  final VoidCallback onUnlocked;

  @override
  State<ParentGate> createState() => _ParentGateState();
}

class _ParentGateState extends State<ParentGate> {
  final TextEditingController _ctrl = TextEditingController();
  bool? _isFirstRun;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _loadMode();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _loadMode() async {
    final hash = await ParentGate.readSetting(ParentGate.hashKey);
    if (mounted) setState(() => _isFirstRun = (hash == null || hash.isEmpty));
  }

  Future<void> _submit() async {
    if (_busy) return;
    final input = _ctrl.text.trim();
    if (input.length < 4) {
      setState(() => _error = '密码至少 4 位数字哦');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (_isFirstRun == true) {
        await ParentGate.writeSetting(ParentGate.hashKey, ParentGate.hashPin(input));
        if (mounted) widget.onUnlocked();
        return;
      }
      final stored = await ParentGate.readSetting(ParentGate.hashKey);
      if (stored != null && stored == ParentGate.hashPin(input)) {
        if (mounted) widget.onUnlocked();
      } else {
        final hint = await ParentGate.readSetting(ParentGate.hintKey);
        if (mounted) {
          setState(() {
            _error = (hint != null && hint.isNotEmpty)
                ? '密码不对，再试试（提示：$hint）'
                : '密码不对，再试试';
            _ctrl.clear();
          });
        }
      }
    } catch (e) {
      if (mounted) setState(() => _error = '校验失败：$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isFirstRun == null) {
      return const AlertDialog(
        backgroundColor: AppColors.creamCard,
        content: Padding(
          padding: EdgeInsets.all(16),
          child: SizedBox(height: 48, child: Center(child: CircularProgressIndicator())),
        ),
      );
    }
    final first = _isFirstRun!;
    return AlertDialog(
      backgroundColor: AppColors.creamCard,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      title: Text(first && widget.title == '家长代管台' ? '设置家长密码' : widget.title),
      content: TextField(
        controller: _ctrl,
        obscureText: true,
        keyboardType: TextInputType.number,
        autofocus: true,
        enabled: !_busy,
        decoration: InputDecoration(
          hintText: first ? '设置 4–6 位数字密码' : '请输入家长密码',
          errorText: _error,
          prefixIcon: const Icon(Icons.lock_rounded, color: AppColors.inkMuted),
        ),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(false),
          child: const Text('取消', style: TextStyle(color: AppColors.inkMuted)),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.coralStart,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
          onPressed: _busy ? null : _submit,
          child: first
              ? const Text('设置并进入')
              : (_busy
                  ? const SizedBox(
                      width: 16, height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : Text(widget.confirmLabel)),
        ),
      ],
    );
  }
}

/// 设置新密码表单（修改密码第二步）
class _NewPasswordForm extends StatefulWidget {
  const _NewPasswordForm();

  static Future<bool> show(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const _NewPasswordForm(),
    );
    return ok ?? false;
  }

  @override
  State<_NewPasswordForm> createState() => _NewPasswordFormState();
}

class _NewPasswordFormState extends State<_NewPasswordForm> {
  final TextEditingController _pwd = TextEditingController();
  final TextEditingController _pwd2 = TextEditingController();
  final TextEditingController _hint = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _pwd.dispose();
    _pwd2.dispose();
    _hint.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    final p1 = _pwd.text.trim();
    final p2 = _pwd2.text.trim();
    if (p1.length < 4 || p1.length > 6) {
      setState(() => _error = '新密码需为 4–6 位数字');
      return;
    }
    if (p1 != p2) {
      setState(() => _error = '两次输入的新密码不一致');
      return;
    }
    setState(() => _busy = true);
    try {
      await ParentGate.writeSetting(ParentGate.hashKey, ParentGate.hashPin(p1));
      await ParentGate.writeSetting(ParentGate.hintKey, _hint.text.trim());
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('家长密码已更新')),
        );
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      if (mounted) setState(() {
        _busy = false;
        _error = '保存失败：$e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    InputDecoration dec(String label, String hintText) => InputDecoration(
          labelText: label,
          hintText: hintText,
          prefixIcon: const Icon(Icons.lock_outline_rounded, color: AppColors.inkMuted),
        );
    return AlertDialog(
      backgroundColor: AppColors.creamCard,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      title: const Text('设置新密码'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _pwd,
            obscureText: true,
            keyboardType: TextInputType.number,
            enabled: !_busy,
            decoration: dec('新密码', '4–6 位数字'),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _pwd2,
            obscureText: true,
            keyboardType: TextInputType.number,
            enabled: !_busy,
            decoration: dec('确认新密码', '再输一次'),
            onSubmitted: (_) => _submit(),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _hint,
            enabled: !_busy,
            decoration: dec('密保提示（选填）', '忘了密码时提醒自己'),
          ),
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(_error!, style: const TextStyle(fontSize: 12, color: Color(0xFFC52824))),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(false),
          child: const Text('取消', style: TextStyle(color: AppColors.inkMuted)),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.coralStart,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
          onPressed: _busy ? null : _submit,
          child: _busy
              ? const SizedBox(
                  width: 16, height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                )
              : const Text('保存'),
        ),
      ],
    );
  }
}
