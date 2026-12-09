import 'dart:convert';

import '../../ai/providers/ai_provider_factory.dart';
import '../../data/db.dart' show Category;

/// 一条 AI 建议的导入分类映射。
///
/// 只包含源分类名与目标分类名，不含金额、商户、备注等账单明细。
final class CategoryMappingSuggestion {
  const CategoryMappingSuggestion({
    required this.sourceName,
    required this.categoryName,
    required this.confidence,
    this.reason,
  });

  final String sourceName;
  final String categoryName;
  final double confidence;
  final String? reason;
}

/// 请求模型为未匹配的导入源分类给出映射建议。
///
/// 由用户主动触发（导入第 2 步按钮），只发送分类名称。失败的解析结果一律
/// 丢弃，调用方按“没有建议”降级处理，不阻塞导入。
final class CategoryMappingSuggestionService {
  const CategoryMappingSuggestionService();

  /// 低于该置信度的建议只展示、不自动采用。
  static const double minimumConfidence = 0.7;

  /// 单次最多发送的未匹配分类数量，限制 token 与延迟。
  static const int maximumSourceNames = 30;

  static const _systemPrompt =
      'You map imported ledger category names to an existing category list. '
      'Reply with JSON only: [{"source":"...","category":"...","confidence":0.0-1.0,"reason":"..."}]. '
      'Use only category names from the provided list. If nothing fits, omit that source. '
      'Never invent categories and never translate the source names.';

  Future<List<CategoryMappingSuggestion>> suggest({
    required List<String> sourceNames,
    required List<Category> categories,
  }) async {
    final names = _boundedNames(sourceNames);
    if (names.isEmpty || categories.isEmpty) return const [];
    final candidates = categories
        .where((category) => category.name.trim().isNotEmpty)
        .take(120)
        .map((category) => '${category.name} (${category.kind})')
        .toList();
    if (candidates.isEmpty) return const [];

    final prompt = jsonEncode({
      'sourceCategories': names,
      'targetCategories': candidates,
    });
    final raw = await AIProviderFactory.chat(
      prompt,
      logTag: 'ImportCategoryMapping',
      systemPrompt: _systemPrompt,
    );
    return parse(raw, categories);
  }

  /// 解析与校验模型输出；任何越界结果被丢弃而不是猜测。
  static List<CategoryMappingSuggestion> parse(
    String raw,
    List<Category> categories,
  ) {
    final decoded = _decodeJsonArray(raw);
    if (decoded == null) return const [];
    final byName = {for (final category in categories) category.name: category};
    final suggestions = <CategoryMappingSuggestion>[];
    final seen = <String>{};
    for (final item in decoded) {
      if (item is! Map) continue;
      final source = item['source'];
      final target = item['category'];
      if (source is! String || target is! String) continue;
      final sourceName = source.trim();
      final categoryName = target.trim();
      if (sourceName.isEmpty || !byName.containsKey(categoryName)) continue;
      if (!seen.add(sourceName)) continue;
      final rawConfidence = item['confidence'];
      final confidence = rawConfidence is num
          ? rawConfidence.toDouble().clamp(0.0, 1.0)
          : 0.0;
      final reason = item['reason'];
      suggestions.add(
        CategoryMappingSuggestion(
          sourceName: sourceName,
          categoryName: categoryName,
          confidence: confidence,
          reason: reason is String && reason.trim().isNotEmpty
              ? reason.trim().substring(0, reason.trim().length.clamp(0, 120))
              : null,
        ),
      );
      if (suggestions.length >= maximumSourceNames) break;
    }
    return suggestions;
  }

  static List<String> _boundedNames(List<String> names) {
    final result = <String>[];
    final seen = <String>{};
    for (final name in names) {
      final trimmed = name.trim();
      if (trimmed.isEmpty || !seen.add(trimmed)) continue;
      result.add(trimmed);
      if (result.length >= maximumSourceNames) break;
    }
    return result;
  }

  static List<dynamic>? _decodeJsonArray(String raw) {
    final start = raw.indexOf('[');
    final end = raw.lastIndexOf(']');
    if (start < 0 || end <= start) return null;
    try {
      final decoded = jsonDecode(raw.substring(start, end + 1));
      return decoded is List ? decoded : null;
    } catch (_) {
      return null;
    }
  }
}
