import 'package:flutter/material.dart';
import '../data/app_database.dart';
import '../data/ledger_repository.dart';
import '../models/ledger_models.dart';
import '../theme/app_theme.dart';
import '../widgets/parent_gate.dart';
import '../widgets/warm_cards.dart';
import 'garden_screen.dart';
import 'home_screen.dart';
import 'parent_desk_screen.dart';
import 'record_sheet.dart';
import 'wishes_screen.dart';

/// 主壳：64px 高圆角阴影底部标签栏 + 中间凸起圆角方形悬浮 `+` 按钮（带按压微动效）+ 空状态保护
class RootShell extends StatefulWidget {
  const RootShell({super.key});

  @override
  State<RootShell> createState() => _RootShellState();
}

class _RootShellState extends State<RootShell> {
  final _repo = LedgerRepository(AppDatabase.instance);
  int _tabIndex = 0; // 0首页 1花园 2心愿 3代管台
  int? _activeChildId;
  FamilyOverview? _family;
  String? _error;

  /// 家长代管台解锁时间戳：5 分钟内切回免密，超时或退到后台需重新校验
  DateTime? _parentUnlockedAt;
  static const Duration _parentSessionTtl = Duration(minutes: 5);

  bool get _parentSessionValid =>
      _parentUnlockedAt != null &&
      DateTime.now().difference(_parentUnlockedAt!) < _parentSessionTtl;

  Future<void> _openParentDesk() async {
    if (_parentSessionValid) {
      if (mounted) setState(() => _tabIndex = 3);
      return;
    }
    final ok = await ParentGate.verify(context);
    if (ok && mounted) {
      _parentUnlockedAt = DateTime.now();
      setState(() => _tabIndex = 3);
    }
  }

  @override
  void initState() {
    super.initState();
    _reload();
    WidgetsBinding.instance.addObserver(_lifecycleObserver);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(_lifecycleObserver);
    super.dispose();
  }

  late final _LifecycleObserver _lifecycleObserver = _LifecycleObserver(() {
    if (mounted) _parentUnlockedAt = null;
  });

  Future<void> _reload() async {
    try {
      final fam = await _repo.getAllChildrenOverview();
      if (!mounted) return;
      setState(() {
        _family = fam;
        _error = null;
        if (fam.childrenOverviews.isEmpty) {
          _activeChildId = null;
        } else {
          final exists = fam.childrenOverviews.any((e) => e.child.id == _activeChildId);
          if (!exists) _activeChildId = fam.childrenOverviews.first.child.id;
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    }
  }

  void _openRecordSheet() {
    final fam = _family;
    if (fam == null || fam.childrenOverviews.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请先添加一个孩子账号，再开始记红包吧')),
      );
      _openParentDesk();
      return;
    }
    final children = fam.childrenOverviews.map((e) => e.child).toList();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => RecordSheet(
        repository: _repo,
        children: children,
        initialChildId: _activeChildId ?? children.first.id,
        onSaved: _reload,
      ),
    );
  }

  Future<void> _showAddChildDialog() async {
    final result = await showDialog<_AddChildResult>(
      context: context,
      builder: (_) => const _AddChildDialog(),
    );
    if (result == null || !mounted) return;

    final newId = await _repo.addChild(
      name: result.name,
      avatarKey: result.avatarKey,
      themeColor: result.themeColor,
      birthDate: result.birthDate,
    );
    if (!mounted) return;
    _activeChildId = newId;
    await _reload();
  }

  Widget _buildEmptyState(String title, String subtitle) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 24, 24, 110),
        child: SoftCard(
          radius: 26,
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 68,
                height: 68,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  boxShadow: AppColors.heroShadow,
                ),
                clipBehavior: Clip.antiAlias,
                child: Image.asset(
                  'assets/icon/app_icon.png',
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => Container(
                    color: AppColors.cashBg,
                    child: const Icon(Icons.savings_rounded, size: 32, color: AppColors.cashIcon),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AppColors.inkSlate)),
              const SizedBox(height: 6),
              Text(subtitle, textAlign: TextAlign.center, style: const TextStyle(fontSize: 13, color: AppColors.inkMuted, height: 1.45)),
              const SizedBox(height: 18),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.coralStart,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                ),
                onPressed: _showAddChildDialog,
                icon: const Icon(Icons.person_add_alt_1_rounded, size: 18),
                label: const Text('添加第一个孩子'),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: _openParentDesk,
                child: const Text('前往家长代管台', style: TextStyle(color: AppColors.inkMuted)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return Scaffold(body: Center(child: Text('账本加载失败：$_error')));
    }
    final fam = _family;
    if (fam == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final hasChildren = fam.childrenOverviews.isNotEmpty;
    final List<Widget> pages;

    if (!hasChildren) {
      pages = [
        _buildEmptyState('小金库已清空，准备就绪', '基础亲友标签与人民币现金字典已保留，先添加一个孩子账号开启真实记账吧。'),
        _buildEmptyState('还没有投资花园', '添加孩子账号后，可在家长代管台录入名义持仓的股票或 ETF 代码与名称。'),
        _buildEmptyState('还没有心愿罐', '添加孩子账号后，可以和宝贝一起种下第一个储蓄心愿。'),
        ParentDeskScreen(
          key: const ValueKey('parent_desk'),
          repository: _repo,
          familyOverview: fam,
          onChanged: _reload,
          onAddChild: _showAddChildDialog,
        ),
      ];
    } else {
      final children = fam.childrenOverviews.map((e) => e.child).toList();
      final currentOv = fam.childrenOverviews.firstWhere(
        (e) => e.child.id == _activeChildId,
        orElse: () => fam.childrenOverviews.first,
      );
      pages = [
        HomeScreen(
          key: const ValueKey('home_tab'),
          children: children,
          overview: currentOv,
          onSelectChild: (id) => setState(() => _activeChildId = id),
          onAddChild: _showAddChildDialog,
          repository: _repo,
          onChanged: _reload,
        ),
        GardenScreen(
          key: const ValueKey('garden_tab'),
          overview: currentOv,
        ),
        WishesScreen(
          key: const ValueKey('wishes_tab'),
          repository: _repo,
          overview: currentOv,
          onChanged: _reload,
        ),
        ParentDeskScreen(
          key: const ValueKey('parent_desk'),
          repository: _repo,
          familyOverview: fam,
          onChanged: _reload,
          onAddChild: _showAddChildDialog,
        ),
      ];
    }

    return Scaffold(
      extendBody: true,
      body: SafeArea(
        bottom: false,
        child: IndexedStack(
          index: _tabIndex,
          children: pages,
        ),
      ),
      bottomNavigationBar: _CustomBottomBar(
        currentIndex: _tabIndex,
        pendingCount: fam.totalPendingCount,
        onTap: (i) {
          if (i == 3) {
            _openParentDesk();
          } else {
            setState(() => _tabIndex = i);
          }
        },
        onAddTap: _openRecordSheet,
      ),
    );
  }
}

class _AddChildResult {
  const _AddChildResult({
    required this.name,
    required this.avatarKey,
    required this.themeColor,
    required this.birthDate,
  });

  final String name;
  final String avatarKey;
  final String themeColor;
  final DateTime birthDate;
}

class _AddChildDialog extends StatefulWidget {
  const _AddChildDialog();

  @override
  State<_AddChildDialog> createState() => _AddChildDialogState();
}

class _AddChildDialogState extends State<_AddChildDialog> {
  final _nameCtrl = TextEditingController();
  String _avatarKey = 'panda';
  String _themeColor = '#5B8DEF';
  DateTime _birthDate = DateTime(2023, 5, 1);

  static const _avatars = [
    ('bear', '🐻'),
    ('bunny', '🐰'),
    ('cat', '🐱'),
    ('fox', '🦊'),
    ('panda', '🐼'),
    ('star', '🌟'),
  ];
  static const _colors = ['#FF8A4C', '#24A184', '#5B8DEF', '#E06C9F'];

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final handover = DateTime(_birthDate.year + 18, _birthDate.month, _birthDate.day);
    return AlertDialog(
      backgroundColor: AppColors.creamCard,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      title: const Text('添加孩子账号'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _nameCtrl,
              decoration: const InputDecoration(hintText: '孩子昵称，如：果果'),
            ),
            const SizedBox(height: 12),
            const Text('选择头像', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              children: _avatars.map((a) {
                return ChoiceChip(
                  label: Text(a.$2, style: const TextStyle(fontSize: 16)),
                  selected: _avatarKey == a.$1,
                  selectedColor: AppColors.cashBg,
                  onSelected: (_) => setState(() => _avatarKey = a.$1),
                );
              }).toList(),
            ),
            const SizedBox(height: 12),
            const Text('主题色', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 10,
              children: _colors.map((hex) {
                final col = AppColors.parseHex(hex);
                final sel = _themeColor == hex;
                return GestureDetector(
                  onTap: () => setState(() => _themeColor = hex),
                  child: Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: col,
                      shape: BoxShape.circle,
                      border: sel ? Border.all(color: AppColors.inkSlate, width: 2.5) : null,
                    ),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 12),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                '出生日期：${_birthDate.year}-${_birthDate.month.toString().padLeft(2, '0')}-${_birthDate.day.toString().padLeft(2, '0')}',
              ),
              subtitle: Text(
                '自动推导 18 岁交接日：${handover.year}-${handover.month.toString().padLeft(2, '0')}-${handover.day.toString().padLeft(2, '0')}',
              ),
              trailing: const Icon(Icons.calendar_today_rounded, size: 18),
              onTap: () async {
                final picked = await showDatePicker(
                  context: context,
                  initialDate: _birthDate,
                  firstDate: DateTime(2008, 1, 1),
                  lastDate: DateTime.now(),
                );
                if (picked != null && mounted) {
                  setState(() => _birthDate = picked);
                }
              },
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppColors.coralStart),
          onPressed: () {
            final name = _nameCtrl.text.trim();
            if (name.isEmpty) {
              Navigator.of(context).pop();
              return;
            }
            Navigator.of(context).pop(
              _AddChildResult(
                name: name,
                avatarKey: _avatarKey,
                themeColor: _themeColor,
                birthDate: _birthDate,
              ),
            );
          },
          child: const Text('创建并建账户'),
        ),
      ],
    );
  }
}

class _CustomBottomBar extends StatelessWidget {
  const _CustomBottomBar({
    required this.currentIndex,
    required this.pendingCount,
    required this.onTap,
    required this.onAddTap,
  });

  final int currentIndex;
  final int pendingCount;
  final ValueChanged<int> onTap;
  final VoidCallback onAddTap;

  @override
  Widget build(BuildContext context) {
    final bottomPad = MediaQuery.of(context).padding.bottom;
    return SizedBox(
      height: 82 + bottomPad,
      child: Stack(
        alignment: Alignment.bottomCenter,
        children: [
          Container(
            height: 64 + bottomPad,
            padding: EdgeInsets.only(bottom: bottomPad, left: 10, right: 10),
            decoration: const BoxDecoration(
              color: Color(0xFAFFF9F2),
              borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
              border: Border(top: BorderSide(color: Color(0xAAFFFFFF), width: 1)),
              boxShadow: [
                BoxShadow(color: Color(0x182B3A55), blurRadius: 22, offset: Offset(0, -5)),
              ],
            ),
            child: Row(
              children: [
                Expanded(child: _NavItem(icon: Icons.home_rounded, label: '首页', selected: currentIndex == 0, onTap: () => onTap(0))),
                Expanded(child: _NavItem(icon: Icons.park_rounded, label: '花园', selected: currentIndex == 1, onTap: () => onTap(1))),
                const SizedBox(width: 68),
                Expanded(child: _NavItem(icon: Icons.favorite_rounded, label: '心愿', selected: currentIndex == 2, onTap: () => onTap(2))),
                Expanded(
                  child: _NavItem(
                    icon: Icons.admin_panel_settings_rounded,
                    label: pendingCount > 0 ? '代管($pendingCount)' : '代管台',
                    selected: currentIndex == 3,
                    onTap: () => onTap(3),
                  ),
                ),
              ],
            ),
          ),
          Positioned(
            bottom: 21 + bottomPad,
            child: _AnimatedAddFab(onTap: onAddTap),
          ),
        ],
      ),
    );
  }
}

/// 监听应用退到后台，用于清空家长代管台的免密会话
class _LifecycleObserver with WidgetsBindingObserver {
  _LifecycleObserver(this._onBackground);

  final VoidCallback _onBackground;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.detached) {
      _onBackground();
    }
  }
}

class _AnimatedAddFab extends StatefulWidget {
  const _AnimatedAddFab({required this.onTap});

  final VoidCallback onTap;

  @override
  State<_AnimatedAddFab> createState() => _AnimatedAddFabState();
}

class _AnimatedAddFabState extends State<_AnimatedAddFab> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => setState(() => _pressed = true),
      onTapCancel: () => setState(() => _pressed = false),
      onTapUp: (_) {
        setState(() => _pressed = false);
        widget.onTap();
      },
      child: AnimatedScale(
        scale: _pressed ? 0.91 : 1.0,
        duration: const Duration(milliseconds: 110),
        curve: Curves.easeOut,
        child: Container(
          width: 56,
          height: 56,
          decoration: BoxDecoration(
            gradient: AppColors.kidsHeroGradient,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: const Color(0x88FFFFFF), width: 1.5),
            boxShadow: AppColors.fabShadow,
          ),
          child: const Icon(Icons.add_rounded, color: Colors.white, size: 31),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? AppColors.inkSlate : AppColors.inkMuted;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            decoration: BoxDecoration(
              color: selected ? AppColors.cashBg : Colors.transparent,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Icon(icon, size: 22, color: selected ? AppColors.coralMid : color),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: TextStyle(fontSize: 11, fontWeight: selected ? FontWeight.w700 : FontWeight.w500, color: color),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}
