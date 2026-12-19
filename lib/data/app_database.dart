import 'package:flutter/services.dart' show rootBundle;
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// 本地 SQLite 数据库管理 V2（9 张范式化表 + 双触发器 + 双孩乐乐/安安 + 真实股票/ETF代码与名称）
class AppDatabase {
  AppDatabase._();
  static final AppDatabase instance = AppDatabase._();

  static const String _dbName = 'kids_red_envelope_v2.db';
  static const int _dbVersion = 1;

  Database? _db;

  Future<Database> get database async {
    if (_db != null) return _db!;
    _db = await _openAndInit();
    return _db!;
  }

  Future<Database> _openAndInit() async {
    final dbDir = await getDatabasesPath();
    final fullPath = p.join(dbDir, _dbName);
    return openDatabase(
      fullPath,
      version: _dbVersion,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON;');
      },
      onCreate: (db, version) async {
        final rawSql = await rootBundle.loadString('assets/sql/schema.sql');
        for (final stmt in _splitSqlStatements(rawSql)) {
          await db.execute(stmt);
        }
        await _seedMultiChildDemo(db);
      },
    );
  }

  List<String> _splitSqlStatements(String script) {
    final cleaned = script
        .split('\n')
        .where((line) => !line.trimLeft().startsWith('--'))
        .join('\n');

    final statements = <String>[];
    final buf = StringBuffer();
    var inTrigger = false;

    for (final line in cleaned.split('\n')) {
      final upper = line.toUpperCase();
      if (upper.contains('CREATE TRIGGER')) inTrigger = true;
      buf.writeln(line);
      final trimmed = line.trim();
      if (inTrigger) {
        if (trimmed.toUpperCase() == 'END;') {
          statements.add(buf.toString().trim());
          buf.clear();
          inTrigger = false;
        }
      } else if (trimmed.endsWith(';')) {
        final stmt = buf.toString().trim();
        if (stmt.isNotEmpty) statements.add(stmt);
        buf.clear();
      }
    }
    final tail = buf.toString().trim();
    if (tail.isNotEmpty) statements.add(tail);
    return statements;
  }

  Future<void> _seedMultiChildDemo(Database db) async {
    await db.transaction((txn) async {
      // 1. 预置两个孩子
      final leleId = await txn.insert('children', {
        'name': '乐乐', 'avatar_key': 'bear', 'theme_color': '#FF8A4C',
        'birth_date': '2018-06-01', 'handover_date': '2036-06-01', 'default_currency': 'CNY',
      });
      final ananId = await txn.insert('children', {
        'name': '安安', 'avatar_key': 'bunny', 'theme_color': '#24A184',
        'birth_date': '2021-09-15', 'handover_date': '2039-09-15', 'default_currency': 'CNY',
      });

      // 2. 各自独立的 3 个账户
      final lelePocket = await txn.insert('accounts', {'child_id': leleId, 'name': '现金口袋', 'account_type': 'CASH_POCKET', 'currency': 'CNY'});
      final leleCard = await txn.insert('accounts', {'child_id': leleId, 'name': '儿童成长卡', 'account_type': 'BANK_DEMAND', 'currency': 'CNY'});
      final leleBroker = await txn.insert('accounts', {'child_id': leleId, 'name': '代持券商户', 'account_type': 'BROKERAGE', 'currency': 'CNY'});

      final ananPocket = await txn.insert('accounts', {'child_id': ananId, 'name': '现金口袋', 'account_type': 'CASH_POCKET', 'currency': 'CNY'});
      final ananCard = await txn.insert('accounts', {'child_id': ananId, 'name': '儿童成长卡', 'account_type': 'BANK_DEMAND', 'currency': 'CNY'});
      final ananBroker = await txn.insert('accounts', {'child_id': ananId, 'name': '代持券商户', 'account_type': 'BROKERAGE', 'currency': 'CNY'});

      // 3. 真实清晰的股票/ETF 字典（代码 + 名称 + 市场 + 币种）
      final cnyId = await txn.insert('assets', {'symbol': 'CNY', 'name': '人民币现金', 'asset_type': 'CASH', 'market': 'NONE', 'currency': 'CNY'});
      final etf300Id = await txn.insert('assets', {'symbol': '510300', 'name': '沪深300ETF', 'asset_type': 'ETF', 'market': 'CN_A', 'currency': 'CNY'});
      final maotaiId = await txn.insert('assets', {'symbol': '600519', 'name': '贵州茅台', 'asset_type': 'STOCK', 'market': 'CN_A', 'currency': 'CNY'});
      final ndxId = await txn.insert('assets', {'symbol': '513100', 'name': '纳指ETF', 'asset_type': 'ETF', 'market': 'CN_A', 'currency': 'CNY'});
      await txn.insert('assets', {'symbol': '00700', 'name': '腾讯控股', 'asset_type': 'STOCK', 'market': 'HK', 'currency': 'HKD'});
      await txn.insert('assets', {'symbol': 'VOO', 'name': '标普500ETF', 'asset_type': 'ETF', 'market': 'US', 'currency': 'USD'});

      // 4. 赠予人标签
      for (final src in [
        ('爷爷奶奶', 'GRANDPARENT', 1),
        ('外公外婆', 'GRANDPARENT', 2),
        ('亲戚长辈', 'RELATIVE', 3),
        ('爸爸妈妈', 'FRIEND', 4),
        ('其他', 'OTHER', 5),
      ]) {
        await txn.insert('red_envelope_sources', {
          'name': src.$1, 'relationship_type': src.$2, 'sort_order': src.$3, 'is_system': 1,
        });
      }

      // 5. 大宝「乐乐」数据
      await txn.insert('transactions', {
        'child_id': leleId, 'account_id': lelePocket, 'asset_id': cnyId, 'source_id': 1,
        'tx_type': 'RED_ENVELOPE', 'amount_minor': 200000, 'currency': 'CNY', 'tx_date': '2026-02-01',
        'approval_status': 'confirmed', 'confirmed_by': '妈妈', 'confirmed_at': '2026-02-01 20:00:00',
        'sticker_or_note': '春节压岁钱 · 愿乐乐健康成长',
      });
      await txn.insert('transactions', {
        'child_id': leleId, 'account_id': leleCard, 'asset_id': cnyId, 'source_id': 2,
        'tx_type': 'RED_ENVELOPE', 'amount_minor': 400000, 'currency': 'CNY', 'tx_date': '2026-02-02',
        'approval_status': 'confirmed', 'confirmed_by': '爸爸', 'confirmed_at': '2026-02-02 18:30:00',
        'sticker_or_note': '外公外婆新年大红包',
      });
      final wrongId = await txn.insert('transactions', {
        'child_id': leleId, 'account_id': lelePocket, 'asset_id': cnyId, 'source_id': 3,
        'tx_type': 'RED_ENVELOPE', 'amount_minor': 80000, 'currency': 'CNY', 'tx_date': '2026-02-03',
        'approval_status': 'confirmed', 'confirmed_by': '爸爸', 'confirmed_at': '2026-02-03 09:00:00',
        'sticker_or_note': '误记金额',
      });
      await txn.insert('transactions', {
        'child_id': leleId, 'account_id': lelePocket, 'asset_id': cnyId, 'source_id': 3,
        'tx_type': 'REVERSAL', 'amount_minor': -80000, 'currency': 'CNY', 'tx_date': '2026-02-03',
        'approval_status': 'confirmed', 'confirmed_by': '爸爸', 'confirmed_at': '2026-02-03 09:10:00',
        'reversal_of_tx_id': wrongId, 'reversal_reason': '金额录入有误，冲正留痕',
      });
      await txn.insert('transactions', {
        'child_id': leleId, 'account_id': lelePocket, 'asset_id': cnyId,
        'tx_type': 'EXPENSE', 'amount_minor': -4500, 'currency': 'CNY', 'tx_date': '2026-02-12',
        'approval_status': 'pending_parent', 'sticker_or_note': '乐高小恐龙',
      });
      await txn.insert('transactions', {
        'group_id': 'tr-lele-1', 'child_id': leleId, 'account_id': leleCard, 'asset_id': cnyId,
        'tx_type': 'TRANSFER', 'amount_minor': -350000, 'currency': 'CNY', 'tx_date': '2026-02-05',
        'approval_status': 'confirmed', 'confirmed_by': '妈妈', 'confirmed_at': '2026-02-05 10:00:00',
        'sticker_or_note': '转入代持券商户',
      });
      await txn.insert('transactions', {
        'group_id': 'tr-lele-1', 'child_id': leleId, 'account_id': leleBroker, 'asset_id': cnyId,
        'tx_type': 'TRANSFER', 'amount_minor': 350000, 'currency': 'CNY', 'tx_date': '2026-02-05',
        'approval_status': 'confirmed', 'confirmed_by': '妈妈', 'confirmed_at': '2026-02-05 10:00:00',
        'sticker_or_note': '转入代持券商户',
      });
      final leleBuyEtf = await txn.insert('transactions', {
        'child_id': leleId, 'account_id': leleBroker, 'asset_id': etf300Id,
        'tx_type': 'BUY', 'amount_minor': -190500, 'currency': 'CNY', 'tx_date': '2026-02-06',
        'approval_status': 'confirmed', 'confirmed_by': '妈妈', 'confirmed_at': '2026-02-06 15:30:00',
        'sticker_or_note': '510300 · 沪深300ETF',
      });
      await txn.insert('trade_details', {
        'tx_id': leleBuyEtf, 'asset_id': etf300Id, 'trade_action': 'BUY',
        'qty_scaled': 500000000, 'price_scaled': 38000, 'fee_minor': 500, 'currency': 'CNY',
      });
      // 乐乐名义碎股持仓 1 股 600519 · 贵州茅台
      final leleBuyStock = await txn.insert('transactions', {
        'child_id': leleId, 'account_id': leleBroker, 'asset_id': maotaiId,
        'tx_type': 'BUY', 'amount_minor': -148500, 'currency': 'CNY', 'tx_date': '2026-03-01',
        'approval_status': 'confirmed', 'confirmed_by': '妈妈', 'confirmed_at': '2026-03-01 15:30:00',
        'sticker_or_note': '600519 · 贵州茅台',
      });
      await txn.insert('trade_details', {
        'tx_id': leleBuyStock, 'asset_id': maotaiId, 'trade_action': 'BUY',
        'qty_scaled': 1000000, 'price_scaled': 14800000, 'fee_minor': 500, 'currency': 'CNY',
      });
      await txn.insert('transactions', {
        'child_id': leleId, 'account_id': leleBroker, 'asset_id': etf300Id,
        'tx_type': 'DIVIDEND', 'amount_minor': 2800, 'currency': 'CNY', 'tx_date': '2026-06-15',
        'approval_status': 'confirmed', 'confirmed_by': '妈妈', 'confirmed_at': '2026-06-15 16:00:00',
        'sticker_or_note': '510300 · 沪深300ETF 分红',
      });

      // 6. 二宝「安安」独立数据
      await txn.insert('transactions', {
        'child_id': ananId, 'account_id': ananPocket, 'asset_id': cnyId, 'source_id': 1,
        'tx_type': 'RED_ENVELOPE', 'amount_minor': 180000, 'currency': 'CNY', 'tx_date': '2026-02-01',
        'approval_status': 'confirmed', 'confirmed_by': '妈妈', 'confirmed_at': '2026-02-01 20:05:00',
        'sticker_or_note': '春节压岁钱 · 乖乖长大',
      });
      await txn.insert('transactions', {
        'child_id': ananId, 'account_id': ananCard, 'asset_id': cnyId, 'source_id': 2,
        'tx_type': 'RED_ENVELOPE', 'amount_minor': 220000, 'currency': 'CNY', 'tx_date': '2026-02-02',
        'approval_status': 'confirmed', 'confirmed_by': '爸爸', 'confirmed_at': '2026-02-02 18:35:00',
        'sticker_or_note': '外公外婆祝福红包',
      });
      await txn.insert('transactions', {
        'child_id': ananId, 'account_id': ananPocket, 'asset_id': cnyId, 'source_id': 3,
        'tx_type': 'RED_ENVELOPE', 'amount_minor': 30000, 'currency': 'CNY', 'tx_date': '2026-09-15',
        'approval_status': 'pending_parent', 'sticker_or_note': '生日红包 · 舅舅给的',
      });
      await txn.insert('transactions', {
        'group_id': 'tr-anan-1', 'child_id': ananId, 'account_id': ananCard, 'asset_id': cnyId,
        'tx_type': 'TRANSFER', 'amount_minor': -160000, 'currency': 'CNY', 'tx_date': '2026-02-08',
        'approval_status': 'confirmed', 'confirmed_by': '妈妈', 'confirmed_at': '2026-02-08 10:00:00',
        'sticker_or_note': '转入代持券商户',
      });
      await txn.insert('transactions', {
        'group_id': 'tr-anan-1', 'child_id': ananId, 'account_id': ananBroker, 'asset_id': cnyId,
        'tx_type': 'TRANSFER', 'amount_minor': 160000, 'currency': 'CNY', 'tx_date': '2026-02-08',
        'approval_status': 'confirmed', 'confirmed_by': '妈妈', 'confirmed_at': '2026-02-08 10:00:00',
        'sticker_or_note': '转入代持券商户',
      });
      final ananBuyNdx = await txn.insert('transactions', {
        'child_id': ananId, 'account_id': ananBroker, 'asset_id': ndxId,
        'tx_type': 'BUY', 'amount_minor': -150500, 'currency': 'CNY', 'tx_date': '2026-02-09',
        'approval_status': 'confirmed', 'confirmed_by': '妈妈', 'confirmed_at': '2026-02-09 15:30:00',
        'sticker_or_note': '513100 · 纳指ETF',
      });
      await txn.insert('trade_details', {
        'tx_id': ananBuyNdx, 'asset_id': ndxId, 'trade_action': 'BUY',
        'qty_scaled': 1000000000, 'price_scaled': 15000, 'fee_minor': 500, 'currency': 'CNY',
      });
      await txn.insert('transactions', {
        'child_id': ananId, 'account_id': ananBroker, 'asset_id': ndxId,
        'tx_type': 'DIVIDEND', 'amount_minor': 3600, 'currency': 'CNY', 'tx_date': '2026-07-01',
        'approval_status': 'confirmed', 'confirmed_by': '妈妈', 'confirmed_at': '2026-07-01 16:00:00',
        'sticker_or_note': '513100 · 纳指ETF 分红',
      });

      // 7. 收盘价快照
      await txn.insert('asset_prices', {'asset_id': etf300Id, 'price_scaled': 41000, 'currency': 'CNY', 'source': 'MANUAL', 'price_date': '2026-12-18'});
      await txn.insert('asset_prices', {'asset_id': maotaiId, 'price_scaled': 15600000, 'currency': 'CNY', 'source': 'MANUAL', 'price_date': '2026-12-18'});
      await txn.insert('asset_prices', {'asset_id': ndxId, 'price_scaled': 16200, 'currency': 'CNY', 'source': 'MANUAL', 'price_date': '2026-12-18'});

      // 8. 汇率快照
      await txn.insert('fx_rates', {'base_currency': 'USD', 'quote_currency': 'CNY', 'rate_scaled': 7200000, 'rate_date': '2026-12-18', 'source': 'MANUAL'});
      await txn.insert('fx_rates', {'base_currency': 'HKD', 'quote_currency': 'CNY', 'rate_scaled': 920000, 'rate_date': '2026-12-18', 'source': 'MANUAL'});

      // 9. 心愿罐
      await txn.insert('goals', {
        'child_id': leleId, 'title': '骑着新自行车去公园',
        'target_amount_minor': 100000, 'saved_amount_minor': 68000,
        'currency': 'CNY', 'linked_account_id': lelePocket, 'status': 'ACTIVE',
      });
      await txn.insert('goals', {
        'child_id': ananId, 'title': '一套超级绘本故事书',
        'target_amount_minor': 50000, 'saved_amount_minor': 24000,
        'currency': 'CNY', 'linked_account_id': ananPocket, 'status': 'ACTIVE',
      });
    });
  }
}
