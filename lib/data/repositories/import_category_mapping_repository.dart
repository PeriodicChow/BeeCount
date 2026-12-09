import 'package:drift/drift.dart';

import '../db.dart';

/// 导入账单时保存的分类映射：源分类名 → 本账本目标分类。
///
/// 作用域是「账本 + 来源类型」；只存本机，不写 [LocalChanges]，因此不参与云同步。
final class ImportCategoryMappingRepository {
  ImportCategoryMappingRepository(this._db);

  final BeeDatabase _db;

  /// 读取某个账本 + 来源类型下已保存的映射（源分类名 → 目标分类 ID）。
  Future<Map<String, int>> load({
    required int ledgerId,
    required String sourceType,
  }) async {
    final rows = await (_db.select(_db.importCategoryMappings)
          ..where((table) =>
              table.ledgerId.equals(ledgerId) &
              table.sourceType.equals(sourceType)))
        .get();
    return {for (final row in rows) row.sourceName: row.categoryId};
  }

  /// 写入本次导入确认的映射。`null` 表示该源分类不再保留映射（删除）。
  ///
  /// 只有用户勾选「记住本次映射」时才应调用；空名称与空映射会被忽略。
  Future<void> upsert({
    required int ledgerId,
    required String sourceType,
    required Map<String, int?> mapping,
  }) async {
    final now = DateTime.now();
    await _db.transaction(() async {
      for (final entry in mapping.entries) {
        final sourceName = entry.key.trim();
        if (sourceName.isEmpty) continue;
        final categoryId = entry.value;
        if (categoryId == null) {
          await _deleteOne(
            ledgerId: ledgerId,
            sourceType: sourceType,
            sourceName: sourceName,
          );
          continue;
        }
        final table = _db.importCategoryMappings;
        await _db.into(table).insert(
              ImportCategoryMappingsCompanion.insert(
                ledgerId: ledgerId,
                sourceType: sourceType,
                sourceName: sourceName,
                categoryId: categoryId,
                createdAt: Value(now),
                updatedAt: Value(now),
              ),
              // 唯一约束是 (账本, 来源类型, 源分类名)，不是主键；冲突时更新目标分类。
              onConflict: DoUpdate(
                (_) => ImportCategoryMappingsCompanion(
                  categoryId: Value(categoryId),
                  updatedAt: Value(now),
                ),
                target: [table.ledgerId, table.sourceType, table.sourceName],
              ),
            );
      }
    });
  }

  Future<void> deleteOne({
    required int ledgerId,
    required String sourceType,
    required String sourceName,
  }) async {
    await _deleteOne(
      ledgerId: ledgerId,
      sourceType: sourceType,
      sourceName: sourceName,
    );
  }

  /// 清空某个账本 + 来源类型下的全部映射，仅影响后续导入。
  Future<void> clearSource({
    required int ledgerId,
    required String sourceType,
  }) async {
    await (_db.delete(_db.importCategoryMappings)
          ..where((table) =>
              table.ledgerId.equals(ledgerId) &
              table.sourceType.equals(sourceType)))
        .go();
  }

  Future<void> _deleteOne({
    required int ledgerId,
    required String sourceType,
    required String sourceName,
  }) async {
    await (_db.delete(_db.importCategoryMappings)
          ..where((table) =>
              table.ledgerId.equals(ledgerId) &
              table.sourceType.equals(sourceType) &
              table.sourceName.equals(sourceName)))
        .go();
  }
}
