import 'package:flutter/material.dart';

import '../../core/constants.dart';
import '../../core/network/api.dart';
import '../../core/network/api_client.dart';

/// 每日签到页（对应 uni-app 的 signLog.vue）
class SignLogPage extends StatefulWidget {
  const SignLogPage({super.key});

  @override
  State<SignLogPage> createState() => _SignLogPageState();
}

class _SignLogPageState extends State<SignLogPage> {
  late int _currentYear;
  late int _currentMonth;

  DateTime? _selectedDate;
  static const _weekList = ['日', '一', '二', '三', '四', '五', '六'];

  List<_CalendarDay> _calendarDays = [];
  final List<String> _signedDays = []; // 已签到日期 YYYY-MM-DD
  bool _hasSignedToday = false;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _currentYear = now.year;
    _currentMonth = now.month;
    _selectedDate = now;
    _generateCalendar();
    _loadSignData();
  }

  /// 加载当月已签到记录（GET /sign/sign-data，返回当月已签「日号」数组）
  /// 网页端同款逻辑：整月已签到的日期都打上对勾，而不只是今天。
  ///
  /// 进入页面即「自动请求一次」判定今日是否已签（与「我的」页同款接口），
  /// 避免因日历接口时序/解析问题导致已签到仍显示「立即签到」。
  Future<void> _loadSignData() async {
    // 权威判定：直接请求 /sign 判断今日是否已签到（后端对已签到返回 -4017）
    var hasSignedToday = false;
    try {
      hasSignedToday = await Api.isSignedToday();
    } catch (_) {
      hasSignedToday = false;
    }

    final signedNow = <String>[];
    try {
      final res = await Api.getSignRecords();
      dynamic data = res['data'];
      if (data is List && data.isNotEmpty) {
        for (final item in data) {
          final s = item?.toString() ?? '';
          // 兼容 "19" / "09" / "2026-08-19" 等格式
          String day;
          if (s.length == 10) {
            day = s.substring(8);
          } else {
            day = _p2(int.tryParse(s) ?? 0);
          }
          if (day.isNotEmpty && day != '00') signedNow.add(day);
        }
      }
    } catch (_) {
      // 拉取失败不阻塞页面
    }
    // 生成当前年月下所有已签日期
    final signedDates = <String>[];
    for (final d in signedNow) {
      final dayNum = int.tryParse(d);
      if (dayNum == null) continue;
      final date = DateTime(_currentYear, _currentMonth, dayNum);
      if (date.month == _currentMonth) signedDates.add(_formatDate(date));
    }
    // 以「自动请求」的权威判定为准，同时补充进日历已签标记里
    final today = _formatDate(DateTime.now());
    if (hasSignedToday && !signedDates.contains(today)) {
      signedDates.add(today);
    }
    if (mounted) {
      setState(() {
        _signedDays
          ..clear()
          ..addAll(signedDates);
        _hasSignedToday = hasSignedToday;
      });
      _generateCalendar();
    }
  }

  /// 生成日历数据
  void _generateCalendar() {
    // 当月第一天是星期几
    final firstDay = DateTime(_currentYear, _currentMonth, 1).weekday % 7;
    // 当月天数
    final daysInMonth = DateTime(_currentYear, _currentMonth + 1, 0).day;
    // 上个月天数
    final daysInPrevMonth = DateTime(_currentYear, _currentMonth, 0).day;

    final days = <_CalendarDay>[];

    // 上个月的日期
    for (int i = firstDay - 1; i >= 0; i--) {
      days.add(_CalendarDay(
        day: daysInPrevMonth - i,
        date: DateTime(_currentYear, _currentMonth - 1, daysInPrevMonth - i),
        isCurrentMonth: false,
      ));
    }

    // 当前月份的日期
    for (int i = 1; i <= daysInMonth; i++) {
      final date = DateTime(_currentYear, _currentMonth, i);
      final isToday = _isToday(date);
      final isSigned = _isSigned(date);
      days.add(_CalendarDay(
        day: i,
        date: date,
        isCurrentMonth: true,
        isToday: isToday,
        isSigned: isSigned,
      ));
    }

    // 补足 6 行
    final totalDays = (days.length / 7).ceil() * 7;
    for (int i = 1; i <= totalDays - days.length; i++) {
      days.add(_CalendarDay(
        day: i,
        date: DateTime(_currentYear, _currentMonth + 1, i),
        isCurrentMonth: false,
      ));
    }

    setState(() => _calendarDays = days);
  }

  /// 判断是否为今天
  bool _isToday(DateTime date) {
    final now = DateTime.now();
    return date.year == now.year &&
        date.month == now.month &&
        date.day == now.day;
  }

  /// 判断是否已签到
  bool _isSigned(DateTime date) {
    return _signedDays.contains(_formatDate(date));
  }

  String _p2(int v) => v.toString().padLeft(2, '0');

  /// 格式化日期 YYYY-MM-DD
  String _formatDate(DateTime date) {
    return '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
  }

  /// 切换月份
  void _changeMonth(int direction) {
    setState(() {
      _currentMonth += direction;
      if (_currentMonth < 1) {
        _currentMonth = 12;
        _currentYear--;
      } else if (_currentMonth > 12) {
        _currentMonth = 1;
        _currentYear++;
      }
    });
    _generateCalendar();
    _loadSignData();
  }

  /// 选择日期
  void _selectDay(_CalendarDay day) {
    setState(() => _selectedDate = day.date);
  }

  /// 是否选中了今天
  bool get _isTodaySelected {
    final selected = _selectedDate;
    if (selected == null) return false;
    return _isToday(selected);
  }

  /// 处理签到
  Future<void> _handleSign() async {
    try {
      final res = await Api.dailySign();
      if (res['code'] == 1) {
        showToast('签到成功', success: true);
        final today = _formatDate(DateTime.now());
        if (mounted) {
          setState(() {
            if (!_signedDays.contains(today)) {
              _signedDays.add(today);
            }
            _hasSignedToday = true;
          });
          _generateCalendar();
        }
      } else {
        showToast(res['msg']?.toString() ?? '签到失败');
      }
    } catch (_) {
      showToast('签到失败');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.pageBg,
      appBar: AppBar(title: const Text('每日签到')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            _buildCalendarHeader(),
            const SizedBox(height: 12),
            _buildWeekTitle(),
            const SizedBox(height: 12),
            _buildCalendarBody(),
            const SizedBox(height: 24),
            _buildSignButton(),
          ],
        ),
      ),
    );
  }

  /// 日历头部
  Widget _buildCalendarHeader() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        _buildNavBtn(Icons.chevron_left, () => _changeMonth(-1)),
        Text(
          '$_currentYear年$_currentMonth月',
          style: const TextStyle(
            fontSize: 16,
            color: AppColors.textMain,
            fontWeight: FontWeight.bold,
          ),
        ),
        _buildNavBtn(Icons.chevron_right, () => _changeMonth(1)),
      ],
    );
  }

  Widget _buildNavBtn(IconData icon, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Icon(icon, size: 22, color: AppColors.textMain),
      ),
    );
  }

  /// 星期标题
  Widget _buildWeekTitle() {
    return Row(
      children: [
        for (final week in _weekList)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Text(
                week,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 13, color: AppColors.textSub),
              ),
            ),
          ),
      ],
    );
  }

  /// 日历主体
  Widget _buildCalendarBody() {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.05),
            blurRadius: 12,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Wrap(
        children: [
          for (final day in _calendarDays) _buildDayItem(day),
        ],
      ),
    );
  }

  /// 单个日期
  Widget _buildDayItem(_CalendarDay day) {
    final isSelected = _selectedDate != null &&
        day.date.year == _selectedDate!.year &&
        day.date.month == _selectedDate!.month &&
        day.date.day == _selectedDate!.day;

    Color textColor = AppColors.textMain;
    if (!day.isCurrentMonth) {
      textColor = const Color(0xFFCCCCCC);
    } else if (day.isToday) {
      textColor = AppColors.accentGreen;
    } else if (day.isSigned) {
      textColor = AppColors.accentGreen;
    }

    return SizedBox(
      width: MediaQuery.of(context).size.width / 7,
      height: 52,
      child: InkWell(
        onTap: () => _selectDay(day),
        borderRadius: BorderRadius.circular(26),
        child: Container(
          decoration: BoxDecoration(
            color: day.isToday ? const Color(0xFFE8F5E8) : null,
            shape: BoxShape.circle,
            border: isSelected
                ? Border.all(color: AppColors.accentGreen, width: 1.5)
                : null,
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                '${day.day}',
                style: TextStyle(
                  fontSize: 14,
                  color: textColor,
                  fontWeight: day.isToday ? FontWeight.bold : FontWeight.normal,
                ),
              ),
              if (day.isSigned)
                const Text(
                  '✓',
                  style: TextStyle(
                    fontSize: 11,
                    color: AppColors.accentGreen,
                    fontWeight: FontWeight.bold,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// 签到按钮
  Widget _buildSignButton() {
    // 兜底：即便 _hasSignedToday 因异步时序未刷新，也以日历中「今天是否已签」为准，
    // 避免已签到却仍显示「立即签到」。
    final signedToday =
        _hasSignedToday || _isSigned(DateTime.now());
    final disabled = signedToday || !_isTodaySelected;
    return SizedBox(
      width: double.infinity,
      height: 48,
      child: FilledButton(
        onPressed: disabled ? null : _handleSign,
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.accentGreen,
          disabledBackgroundColor: const Color(0xFFCCCCCC),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        child: Text(
          signedToday ? '今日已签到' : '立即签到',
          style: const TextStyle(color: Colors.white, fontSize: 16),
        ),
      ),
    );
  }
}

/// 日历日期数据
class _CalendarDay {
  final int day;
  final DateTime date;
  final bool isCurrentMonth;
  final bool isToday;
  final bool isSigned;

  _CalendarDay({
    required this.day,
    required this.date,
    required this.isCurrentMonth,
    this.isToday = false,
    this.isSigned = false,
  });
}
