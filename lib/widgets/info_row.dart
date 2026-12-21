import 'package:flutter/material.dart';

import '../core/constants.dart';

/// 表单行：左侧标签 + 右侧内容（对应 uni-app 的 info-row）
class InfoRow extends StatelessWidget {
  final String label;
  final Widget child;
  final double labelWidth;
  final EdgeInsetsGeometry padding;

  const InfoRow({
    super.key,
    required this.label,
    required this.child,
    this.labelWidth = 90,
    this.padding = const EdgeInsets.only(bottom: 16),
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(
            width: labelWidth,
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 14,
                color: AppColors.textSub,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          Expanded(child: child),
        ],
      ),
    );
  }
}

/// 可点击的选择行：文本 + 箭头（对应 uni-app 的 picker-row）
class PickerRow extends StatelessWidget {
  final String text;
  final VoidCallback? onTap;
  final bool showArrow;
  final TextStyle? textStyle;

  const PickerRow({
    super.key,
    required this.text,
    this.onTap,
    this.showArrow = true,
    this.textStyle,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          Flexible(
            child: Text(
              text,
              textAlign: TextAlign.right,
              style: textStyle ??
                  const TextStyle(
                    fontSize: 15,
                    color: AppColors.textMain,
                    fontWeight: FontWeight.w500,
                  ),
            ),
          ),
          if (showArrow) ...[
            const SizedBox(width: 6),
            const Icon(Icons.chevron_right, size: 20, color: AppColors.textLight),
          ],
        ],
      ),
    );
  }
}

/// 底部弹出选择器（对应 uni-app 的 picker 组件）
Future<int?> showPickerSheet(
  BuildContext context, {
  required List<String> options,
  int initialIndex = 0,
}) {
  return showModalBottomSheet<int>(
    context: context,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
    ),
    builder: (ctx) {
      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40,
              height: 4,
              margin: const EdgeInsets.only(top: 10),
              decoration: BoxDecoration(
                color: AppColors.border,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const Padding(
              padding: EdgeInsets.all(14),
              child: Text(
                '请选择',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textMain,
                ),
              ),
            ),
            const Divider(height: 1, color: AppColors.borderLight),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: options.length,
                itemBuilder: (ctx, index) {
                  final selected = index == initialIndex;
                  return InkWell(
                    onTap: () => Navigator.pop(ctx, index),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 20, vertical: 16),
                      color: selected
                          ? AppColors.tagBlueBg
                          : Colors.transparent,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            options[index],
                            style: TextStyle(
                              fontSize: 15,
                              color: selected
                                  ? AppColors.info
                                  : AppColors.textMain,
                              fontWeight: selected
                                  ? FontWeight.w600
                                  : FontWeight.normal,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      );
    },
  );
}
