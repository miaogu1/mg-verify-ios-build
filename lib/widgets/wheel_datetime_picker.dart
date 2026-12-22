import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

/// 移动端滚轮日期时间选择器（对齐 license-manager 网页 datetime-local 的原生滚轮效果）
Future<DateTime?> showWheelDateTimePicker(
  BuildContext context, {
  DateTime? initial,
}) async {
  var selected = initial ?? DateTime.now();
  final picked = await showCupertinoModalPopup<DateTime>(
    context: context,
    builder: (ctx) {
      final bottom = MediaQuery.of(ctx).padding.bottom;
      return Container(
        height: 340 + bottom,
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
        ),
        child: Column(
          children: [
            Row(
              children: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('取消'),
                ),
                const Spacer(),
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(selected),
                  child: const Text('确定'),
                ),
              ],
            ),
            Expanded(
              child: CupertinoDatePicker(
                mode: CupertinoDatePickerMode.dateAndTime,
                use24hFormat: true,
                initialDateTime: selected,
                minimumDate: DateTime(2020),
                maximumDate: DateTime(2100),
                onDateTimeChanged: (value) => selected = value,
              ),
            ),
            SizedBox(height: bottom),
          ],
        ),
      );
    },
  );
  return picked;
}
