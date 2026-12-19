import '../models/ledger_models.dart';
import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

/// 通用绘本暖色卡片（圆角 20px，柔和双层轻阴影，可选细边框或渐变）
class SoftCard extends StatelessWidget {
  const SoftCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.color = AppColors.creamCard,
    this.gradient,
    this.borderColor,
    this.radius = 20,
    this.onTap,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color color;
  final Gradient? gradient;
  final Color? borderColor;
  final double radius;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final card = Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: gradient == null ? color : null,
        gradient: gradient,
        borderRadius: BorderRadius.circular(radius),
        border: borderColor == null ? null : Border.all(color: borderColor!, width: 1),
        boxShadow: AppColors.softShadow,
      ),
      child: child,
    );
    if (onTap == null) return card;
    return GestureDetector(onTap: onTap, child: card);
  }
}

/// 虚线流水分割线
class DashedDivider extends StatelessWidget {
  const DashedDivider({super.key});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final count = (constraints.maxWidth / 8).floor();
        return Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: List.generate(
            count,
            (_) => Container(width: 4, height: 1, color: AppColors.dashLine),
          ),
        );
      },
    );
  }
}

/// 圆润光泽渐变进度条（默认 10px 高 + 顶部柔和反光层）
class GrowthProgressBar extends StatelessWidget {
  const GrowthProgressBar({
    super.key,
    required this.progress,
    this.height = 10,
    this.gradient = AppColors.progressGradient,
    this.trackColor = AppColors.softTrack,
  });

  final double progress;
  final double height;
  final Gradient gradient;
  final Color trackColor;

  @override
  Widget build(BuildContext context) {
    final clamped = progress.clamp(0.0, 1.0);
    final renderRatio = clamped <= 0 ? 0.0 : clamped.clamp(0.05, 1.0);
    return LayoutBuilder(
      builder: (context, constraints) {
        return Container(
          width: double.infinity,
          height: height,
          decoration: BoxDecoration(
            color: trackColor,
            borderRadius: BorderRadius.circular(999),
          ),
          alignment: Alignment.centerLeft,
          child: renderRatio <= 0
              ? const SizedBox.shrink()
              : Container(
                  width: constraints.maxWidth * renderRatio,
                  height: height,
                  decoration: BoxDecoration(
                    gradient: gradient,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: Container(
                      margin: EdgeInsets.symmetric(horizontal: height * 0.4, vertical: height * 0.14),
                      height: height * 0.24,
                      decoration: BoxDecoration(
                        color: const Color(0x52FFFFFF),
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),
                ),
        );
      },
    );
  }
}

/// 紧凑型三口袋卡片（柔和渐变图标容器 + 微阴影 + 底部细占比进度条）
class PocketCard extends StatelessWidget {
  const PocketCard({
    super.key,
    required this.icon,
    required this.iconColor,
    required this.bgColor,
    required this.label,
    required this.amountText,
    this.iconGradient,
    this.shareRatio = 0,
  });

  final IconData icon;
  final Color iconColor;
  final Color bgColor;
  final String label;
  final String amountText;
  final Gradient? iconGradient;
  final double shareRatio;

  @override
  Widget build(BuildContext context) {
    final clampedRatio = shareRatio.clamp(0.0, 1.0);
    return Container(
      padding: const EdgeInsets.fromLTRB(11, 12, 11, 11),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0x70FFFFFF), width: 1),
        boxShadow: AppColors.softShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: iconGradient == null ? const Color(0xD8FFFFFF) : null,
                  gradient: iconGradient,
                  borderRadius: BorderRadius.circular(11),
                  boxShadow: const [
                    BoxShadow(color: Color(0x142B3A55), blurRadius: 8, offset: Offset(0, 3)),
                  ],
                ),
                child: Icon(icon, size: 17, color: iconGradient == null ? iconColor : Colors.white),
              ),
              const Spacer(),
              Text(
                '${(clampedRatio * 100).round()}%',
                style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: iconColor.withOpacity(0.85)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            label,
            style: const TextStyle(fontSize: 12, color: AppColors.inkMuted, fontWeight: FontWeight.w500),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 3),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              amountText,
              style: const TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.2,
                color: AppColors.inkSlate,
              ),
              maxLines: 1,
            ),
          ),
          const SizedBox(height: 8),
          Container(
            height: 4,
            width: double.infinity,
            decoration: BoxDecoration(
              color: const Color(0x66FFFFFF),
              borderRadius: BorderRadius.circular(999),
            ),
            alignment: Alignment.centerLeft,
            child: FractionallySizedBox(
              widthFactor: clampedRatio <= 0 ? 0.04 : clampedRatio.clamp(0.08, 1.0),
              child: Container(
                height: 4,
                decoration: BoxDecoration(
                  color: iconColor.withOpacity(0.75),
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class StatusBadge extends StatelessWidget {
  const StatusBadge({super.key, required this.text, required this.bg, required this.fg});

  final String text;
  final Color bg;
  final Color fg;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: fg),
      ),
    );
  }
}

/// 卡片内部柔和径向光晕装饰球
class GlowOrb extends StatelessWidget {
  const GlowOrb({super.key, required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            colors: [color, color.withOpacity(0.0)],
          ),
        ),
      ),
    );
  }
}


/// 孩子端「星星积分卡」：显示当前积分余额、可兑换现金金额与最近奖励明细
class PointsStarCard extends StatelessWidget {
  const PointsStarCard({
    super.key,
    required this.pointsBalance,
    required this.pointsRateMinor,
    required this.recentPoints,
    this.maxItems = 3,
  });

  final int pointsBalance;
  final int pointsRateMinor;
  final List<PointsLedgerItem> recentPoints;
  final int maxItems;

  @override
  Widget build(BuildContext context) {
    final cashValueMinor = pointsBalance * pointsRateMinor;
    final items = recentPoints.take(maxItems).toList();
    return SoftCard(
      gradient: const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFFFFF8E1), Color(0xFFFFEFE6)],
      ),
      borderColor: const Color(0xFFFFE09E),
      radius: 22,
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
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFFFFD54F), Color(0xFFFF9800)],
                  ),
                  borderRadius: BorderRadius.circular(12),
                  boxShadow: const [
                    BoxShadow(color: Color(0x28FF9800), blurRadius: 8, offset: Offset(0, 3)),
                  ],
                ),
                child: const Icon(Icons.star_rounded, color: Colors.white, size: 22),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '星星积分卡',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.inkSlate),
                    ),
                    Text(
                      '1 积分 = ${MoneyMath.formatMinor(pointsRateMinor)}',
                      style: const TextStyle(fontSize: 11.5, color: AppColors.pendingInk),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '$pointsBalance 积分',
                    style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: AppColors.pendingInk, letterSpacing: -0.3),
                  ),
                  Text(
                    '≈ ${MoneyMath.formatMinor(cashValueMinor)}',
                    style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: AppColors.cashIcon),
                  ),
                ],
              ),
            ],
          ),
          if (items.isNotEmpty) ...[
            const SizedBox(height: 11),
            const DashedDivider(),
            const SizedBox(height: 9),
            for (var i = 0; i < items.length; i++) ...[
              if (i > 0) const SizedBox(height: 6),
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      color: items[i].isPenalty ? const Color(0xFFFCEEEB) : (items[i].isRedeem ? const Color(0xFFE5F4FF) : const Color(0xD8FFFFFF)),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '${PointsLedgerItem.categoryEmojiOf(items[i].category)} ${items[i].categoryLabel}',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: items[i].isPenalty ? const Color(0xFFA05B52) : (items[i].isRedeem ? AppColors.etfIcon : AppColors.pendingInk),
                      ),
                    ),
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      items[i].note ?? items[i].txDate,
                      style: const TextStyle(fontSize: 12, color: AppColors.inkSlate),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '${items[i].pointsDelta >= 0 ? '+' : ''}${items[i].pointsDelta}',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: items[i].isPenalty ? const Color(0xFFB56B5E) : (items[i].isRedeem ? AppColors.etfIcon : AppColors.growTeal),
                    ),
                  ),
                ],
              ),
            ],
          ] else ...[
            const SizedBox(height: 8),
            const Text(
              '做家务、提前完成作业、拿好成绩或得到老师表扬，都能找爸妈领星星积分哦！',
              style: TextStyle(fontSize: 12, color: AppColors.inkMuted, height: 1.4),
            ),
          ],
        ],
      ),
    );
  }
}
