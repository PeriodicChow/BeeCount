import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:beecount/data/db.dart';
import 'package:beecount/data/repositories/import_category_mapping_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late BeeDatabase db;
  late ImportCategoryMappingRepository repo;

  setUp(() {
    db = BeeDatabase.forTesting(NativeDatabase.memory());
    repo = ImportCategoryMappingRepository(db);
  });

  tearDown(() => db.close());

  test('保存后按账本与来源类型读回，重复写入为覆盖', () async {
    await repo.upsert(
        ledgerId: 1, sourceType: 'alipay', mapping: {'餐饮美食': 10});
    await repo.upsert(
        ledgerId: 1,
        sourceType: 'alipay',
        mapping: {'餐饮美食': 11, '交通出行': 12});

    expect(await repo.load(ledgerId: 1, sourceType: 'alipay'),
        {'餐饮美食': 11, '交通出行': 12});
  });

  test('不同账本与不同来源互不串用', () async {
    await repo.upsert(
        ledgerId: 1, sourceType: 'alipay', mapping: {'餐饮美食': 10});
    await repo.upsert(
        ledgerId: 2, sourceType: 'alipay', mapping: {'餐饮美食': 20});
    await repo.upsert(
        ledgerId: 1, sourceType: 'wechat', mapping: {'餐饮美食': 30});

    expect(await repo.load(ledgerId: 1, sourceType: 'alipay'), {'餐饮美食': 10});
    expect(await repo.load(ledgerId: 2, sourceType: 'alipay'), {'餐饮美食': 20});
    expect(await repo.load(ledgerId: 1, sourceType: 'wechat'), {'餐饮美食': 30});
  });

  test('null 值删除单条映射，clearSource 只清当前来源', () async {
    await repo.upsert(
        ledgerId: 1,
        sourceType: 'alipay',
        mapping: {'餐饮美食': 10, '交通出行': 12});
    await repo.upsert(
        ledgerId: 1, sourceType: 'alipay', mapping: {'交通出行': null});
    expect(await repo.load(ledgerId: 1, sourceType: 'alipay'), {'餐饮美食': 10});

    await repo.upsert(
        ledgerId: 1, sourceType: 'wechat', mapping: {'零售': 22});
    await repo.clearSource(ledgerId: 1, sourceType: 'alipay');
    expect(await repo.load(ledgerId: 1, sourceType: 'alipay'), isEmpty);
    expect(await repo.load(ledgerId: 1, sourceType: 'wechat'), {'零售': 22});
  });
}
