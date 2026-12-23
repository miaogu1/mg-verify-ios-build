import 'package:flutter/material.dart';

import '../../core/constants.dart';
import '../../widgets/glass.dart';

/// 代理端应用列表搜索框 + 分页栏（与开发者端应用列表一致）
class AgentAppSearchBar extends StatelessWidget {
  const AgentAppSearchBar({
    super.key,
    required this.controller,
    required this.label,
  });

  final TextEditingController controller;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: TextField(
        controller: controller,
        decoration: InputDecoration(
          hintText: label,
          prefixIcon: const Icon(Icons.search),
          suffixIcon: controller.text.isEmpty
              ? null
              : IconButton(
                  icon: const Icon(Icons.clear, color: AppColors.textLight),
                  onPressed: controller.clear,
                ),
          isDense: true,
          filled: true,
          fillColor: Colors.white,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide.none,
          ),
        ),
      ),
    );
  }
}

class AgentAppPagination extends StatelessWidget {
  const AgentAppPagination({
    super.key,
    required this.current,
    required this.pages,
    required this.total,
    required this.onPage,
  });

  final int current;
  final int pages;
  final int total;
  final ValueChanged<int> onPage;

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      margin: const EdgeInsets.only(top: 2),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      radius: 14,
      shadow: false,
      child: Column(
        children: [
          Text('第 $current/$pages 页 · 共 $total 条',
              style: const TextStyle(fontSize: 12, color: AppColors.textSub)),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              TextButton(
                onPressed: current > 1 ? () => onPage(1) : null,
                child: const Text('首页'),
              ),
              TextButton(
                onPressed: current > 1 ? () => onPage(current - 1) : null,
                child: const Text('上一页'),
              ),
              const SizedBox(width: 8),
              TextButton(
                onPressed: current < pages ? () => onPage(current + 1) : null,
                child: const Text('下一页'),
              ),
              TextButton(
                onPressed: current < pages ? () => onPage(pages) : null,
                child: const Text('尾页'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
