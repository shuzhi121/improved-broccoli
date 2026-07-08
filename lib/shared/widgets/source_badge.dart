import 'package:flutter/material.dart';

/// 结果显示来源标签
class SourceBadge extends StatelessWidget {
  final String source; // 'local' | 'api' | 'not_found' | 'timeout' | 'no_key'

  const SourceBadge({super.key, required this.source});

  @override
  Widget build(BuildContext context) {
    final (String label, Color color) = switch (source) {
      'local' => ('本地词库', Colors.green),
      'api' => ('DeepSeek', Colors.blue),
      'not_found' => ('未收录', Colors.orange),
      'timeout' => ('网络超时', Colors.red),
      'no_key' => ('未配置 Key', Colors.grey),
      _ => ('未知', Colors.grey),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          color: color,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }
}
