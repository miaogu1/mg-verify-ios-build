import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

/// 移动端日期时间滚轮选择器：日期 + 小时 + 分钟三列，
/// 对齐 license-manager 使用 datetime-local 时的手机端滚轮效果。
Future<DateTime?> showWheelDateTimePicker(
  BuildContext context, {
  DateTime? initial,
}) {
  return showCupertinoModalPopup<DateTime>(
    context: context,
    builder: (_) => _WheelDateTimeSheet(initial: initial ?? DateTime.now()),
  );
}

class _WheelDateTimeSheet extends StatefulWidget {
  const _WheelDateTimeSheet({required this.initial});

  final DateTime initial;

  @override
  State<_WheelDateTimeSheet> createState() => _WheelDateTimeSheetState();
}

class _WheelDateTimeSheetState extends State<_WheelDateTimeSheet> {
  static final DateTime _minDate = DateTime(2020, 1, 1);
  static final DateTime _maxDate = DateTime(2100, 12, 31);
  static const _weekdays = ['一', '二', '三', '四', '五', '六', '日'];

  late DateTime _selected;
  late FixedExtentScrollController _dateCtrl;
  late FixedExtentScrollController _hourCtrl;
  late FixedExtentScrollController _minuteCtrl;
  bool _showCalendar = false;

  int get _dayCount => _maxDate.difference(_minDate).inDays + 1;

  int get _dateIndex {
    final day = DateTime(_selected.year, _selected.month, _selected.day);
    return day.difference(_minDate).inDays.clamp(0, _dayCount - 1);
  }

  @override
  void initState() {
    super.initState();
    _selected = widget.initial;
    _dateCtrl = FixedExtentScrollController(initialItem: _dateIndex);
    _hourCtrl =
        FixedExtentScrollController(initialItem: _selected.hour);
    _minuteCtrl =
        FixedExtentScrollController(initialItem: _selected.minute);
  }

  @override
  void dispose() {
    _dateCtrl.dispose();
    _hourCtrl.dispose();
    _minuteCtrl.dispose();
    super.dispose();
  }

  String get _headerText {
    final d = _selected;
    return '${d.year}年${d.month}月${d.day}日星期${_weekdays[d.weekday - 1]}';
  }

  String _two(int n) => n.toString().padLeft(2, '0');

  void _toggleCalendar() {
    setState(() {
      _showCalendar = !_showCalendar;
    });
    if (!_showCalendar) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (_dateCtrl.hasClients) {
          _dateCtrl.jumpToItem(_dateIndex);
        }
        if (_hourCtrl.hasClients) {
          _hourCtrl.jumpToItem(_selected.hour);
        }
        if (_minuteCtrl.hasClients) {
          _minuteCtrl.jumpToItem(_selected.minute);
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).padding.bottom;
    return ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 28, sigmaY: 28),
        child: Container(
          height: (_showCalendar ? 430 : 370) + bottom,
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xD9FFFFFF), Color(0xB8F4F8FF)],
            ),
            border: Border(
              top: BorderSide(color: Colors.white.withOpacity(0.95), width: 1.2),
            ),
          ),
          child: Column(
        children: [
          const SizedBox(height: 14),
          InkWell(
            onTap: _toggleCalendar,
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _headerText,
                    style: const TextStyle(
                        fontSize: 18,
                        color: Color(0xFF1F2937),
                        fontWeight: FontWeight.w500),
                  ),
                  Icon(
                      _showCalendar
                          ? Icons.arrow_drop_up
                          : Icons.arrow_drop_down,
                      color: const Color(0xFF1F2937),
                      size: 22),
                ],
              ),
            ),
          ),
          const SizedBox(height: 4),
          Expanded(
            child: _showCalendar
                ? CalendarDatePicker(
                    initialDate: _selected,
                    firstDate: _minDate,
                    lastDate: _maxDate,
                    onDateChanged: (date) {
                      setState(() {
                        _selected = DateTime(date.year, date.month, date.day,
                            _selected.hour, _selected.minute, 0);
                      });
                    },
                  )
                : Row(
              children: [
                Expanded(
                  flex: 2,
                  child: CupertinoPicker.builder(
                    itemExtent: 38,
                    backgroundColor: Colors.transparent,
                    scrollController: _dateCtrl,
                    childCount: _dayCount,
                    onSelectedItemChanged: (index) {
                      final day = _minDate.add(Duration(days: index));
                      setState(() {
                        _selected = DateTime(day.year, day.month, day.day,
                            _selected.hour, _selected.minute, 0);
                      });
                    },
                    itemBuilder: (context, index) {
                      final d = _minDate.add(Duration(days: index));
                      return Center(
                        child: Text('${d.month}月${d.day}日',
                            style: const TextStyle(fontSize: 16)),
                      );
                    },
                  ),
                ),
                Expanded(
                  child: CupertinoPicker.builder(
                    itemExtent: 38,
                    backgroundColor: Colors.transparent,
                    scrollController: _hourCtrl,
                    childCount: 24,
                    onSelectedItemChanged: (index) {
                      setState(() {
                        _selected = DateTime(_selected.year, _selected.month,
                            _selected.day, index, _selected.minute, 0);
                      });
                    },
                    itemBuilder: (context, index) => Center(
                      child: Text(_two(index),
                          style: const TextStyle(fontSize: 16)),
                    ),
                  ),
                ),
                Expanded(
                  child: CupertinoPicker.builder(
                    itemExtent: 38,
                    backgroundColor: Colors.transparent,
                    scrollController: _minuteCtrl,
                    childCount: 60,
                    onSelectedItemChanged: (index) {
                      setState(() {
                        _selected = DateTime(_selected.year, _selected.month,
                            _selected.day, _selected.hour, index, 0);
                      });
                    },
                    itemBuilder: (context, index) => Center(
                      child: Text(_two(index),
                          style: const TextStyle(fontSize: 16)),
                    ),
                  ),
                ),
              ],
            ),
          ),
          SizedBox(
            height: 48 + bottom,
            child: Row(
              children: [
                Expanded(
                  child: TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('取消',
                        style: TextStyle(
                            fontSize: 17, color: Color(0xFF1A73E8))),
                  ),
                ),
                Container(
                    width: 1,
                    height: 26,
                    color: const Color(0xFFE0E0E0)),
                Expanded(
                  child: TextButton(
                    onPressed: () => Navigator.of(context).pop(_selected),
                    child: const Text('确定',
                        style: TextStyle(
                            fontSize: 17,
                            color: Color(0xFF1A73E8),
                            fontWeight: FontWeight.w600)),
                  ),
                ),
              ],
            ),
          ),
        ],
          ),
        ),
      ),
    );
  }
}
