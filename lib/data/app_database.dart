import 'package:flutter/services.dart' show rootBundle;
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// 本地 SQLite 数据库管理 V2.11（14 张范式化表 + 增量迁移 + 双触发器 + 奖励积分与礼物兑换）
class AppDatabase {
  AppDatabase._();
  static final AppDatabase instance = AppDatabase._();

  static const String _dbName = 'kids_red_envelope_v2.db';
  static const int _dbVersion = 6;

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
        await _seedSampleGifts(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await _migrateV1ToV2(db);
        }
        if (oldVersion < 3) {
          await _migrateV2ToV3(db);
        }
        if (oldVersion < 4) {
          await _migrateV3ToV4(db);
        }
        if (oldVersion < 5) {
          await _migrateV4ToV5(db);
        }
        if (oldVersion < 6) {
          await _migrateV5ToV6(db);
        }
      },
    );
  }

  Future<void> _addColumnIfMissing(
    Database db,
    String table,
    String column,
    String alterSql,
  ) async {
    final cols = await db.rawQuery('PRAGMA table_info($table)');
    final exists = cols.any((r) => r['name'] == column);
    if (!exists) {
      await db.execute(alterSql);
    }
  }

  Future<void> _migrateV1ToV2(Database db) async {
    await _addColumnIfMissing(
      db,
      'assets',
      'thesis_note',
      'ALTER TABLE assets ADD COLUMN thesis_note TEXT;',
    );
    await _addColumnIfMissing(
      db,
      'goals',
      'goal_kind',
      "ALTER TABLE goals ADD COLUMN goal_kind TEXT NOT NULL DEFAULT 'CONSUMPTION';",
    );
    await db.execute('''
      CREATE TABLE IF NOT EXISTS liabilities (
          id              INTEGER PRIMARY KEY AUTOINCREMENT,
          child_id        INTEGER NOT NULL REFERENCES children(id) ON DELETE CASCADE,
          title           TEXT    NOT NULL,
          principal_minor INTEGER NOT NULL CHECK (principal_minor > 0),
          repaid_minor    INTEGER NOT NULL DEFAULT 0 CHECK (repaid_minor >= 0),
          rate_bps        INTEGER NOT NULL DEFAULT 0 CHECK (rate_bps >= 0),
          currency        TEXT    NOT NULL DEFAULT 'CNY' CHECK (length(currency) = 3),
          status          TEXT    NOT NULL DEFAULT 'ACTIVE' CHECK (status IN ('ACTIVE','PAID_OFF')),
          due_date        TEXT,
          note            TEXT,
          created_at      TEXT    NOT NULL DEFAULT (datetime('now')),
          paid_off_at     TEXT
      );
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_liabilities_child_status ON liabilities(child_id, status);',
    );
  }


  Future<void> _migrateV2ToV3(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS app_settings (
          key        TEXT PRIMARY KEY,
          value      TEXT NOT NULL,
          updated_at TEXT NOT NULL DEFAULT (datetime('now'))
      );
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS points_ledger (
          id             INTEGER PRIMARY KEY AUTOINCREMENT,
          child_id       INTEGER NOT NULL REFERENCES children(id) ON DELETE CASCADE,
          points_delta   INTEGER NOT NULL,
          category       TEXT    NOT NULL CHECK (category IN (
                             'CHORE','HOMEWORK','GOOD_GRADE','TEACHER_PRAISE','OTHER','REDEEM','PENALTY'
                         )),
          note           TEXT,
          tx_date        TEXT    NOT NULL,
          redeemed_tx_id INTEGER REFERENCES transactions(id) ON DELETE SET NULL,
          created_at     TEXT    NOT NULL DEFAULT (datetime('now'))
      );
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_points_child_date ON points_ledger(child_id, tx_date DESC, id DESC);',
    );
    await db.execute(
      "INSERT OR IGNORE INTO app_settings (key, value) VALUES "
      "('points_rate_minor', '100'), "
      "('parent_password_hash', ''), "
      "('parent_password_hint', '');",
    );
  }


  Future<void> _migrateV3ToV4(Database db) async {
    await _addColumnIfMissing(
      db,
      'assets',
      'dividend_yield_bps',
      'ALTER TABLE assets ADD COLUMN dividend_yield_bps INTEGER NOT NULL DEFAULT 0;',
    );
  }


  /// 安全重建 points_ledger 表以支持 'PENALTY' 类别（100% 保留历史积分记录）
  Future<void> _migrateV4ToV5(Database db) async {
    await db.transaction((txn) async {
      await txn.execute('''
        CREATE TABLE IF NOT EXISTS points_ledger_new (
            id             INTEGER PRIMARY KEY AUTOINCREMENT,
            child_id       INTEGER NOT NULL REFERENCES children(id) ON DELETE CASCADE,
            points_delta   INTEGER NOT NULL,
            category       TEXT    NOT NULL CHECK (category IN (
                               'CHORE','HOMEWORK','GOOD_GRADE','TEACHER_PRAISE','OTHER','REDEEM','PENALTY'
                           )),
            note           TEXT,
            tx_date        TEXT    NOT NULL,
            redeemed_tx_id INTEGER REFERENCES transactions(id) ON DELETE SET NULL,
            created_at     TEXT    NOT NULL DEFAULT (datetime('now'))
        );
      ''');
      await txn.execute('''
        INSERT INTO points_ledger_new (id, child_id, points_delta, category, note, tx_date, redeemed_tx_id, created_at)
        SELECT id, child_id, points_delta, category, note, tx_date, redeemed_tx_id, created_at
        FROM points_ledger;
      ''');
      await txn.execute('DROP TABLE points_ledger;');
      await txn.execute('ALTER TABLE points_ledger_new RENAME TO points_ledger;');
      await txn.execute(
        'CREATE INDEX IF NOT EXISTS idx_points_child_date ON points_ledger(child_id, tx_date DESC, id DESC);',
      );
    });
  }

  /// V5 → V6：新增礼物目录与兑换记录表，并写入示例礼物
  Future<void> _migrateV5ToV6(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS gifts (
          id              INTEGER PRIMARY KEY AUTOINCREMENT,
          name            TEXT    NOT NULL,
          emoji           TEXT    NOT NULL DEFAULT '🎁',
          description     TEXT,
          points_cost     INTEGER NOT NULL DEFAULT 0 CHECK (points_cost >= 0),
          cash_minor_cost INTEGER NOT NULL DEFAULT 0 CHECK (cash_minor_cost >= 0),
          stock           INTEGER NOT NULL DEFAULT -1,
          is_active       INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0, 1)),
          sort_order      INTEGER NOT NULL DEFAULT 0,
          created_at      TEXT    NOT NULL DEFAULT (datetime('now')),
          CHECK (points_cost > 0 OR cash_minor_cost > 0)
      );
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS gift_redemptions (
          id               INTEGER PRIMARY KEY AUTOINCREMENT,
          child_id         INTEGER NOT NULL REFERENCES children(id) ON DELETE CASCADE,
          gift_id          INTEGER NOT NULL REFERENCES gifts(id) ON DELETE RESTRICT,
          points_used      INTEGER NOT NULL DEFAULT 0 CHECK (points_used >= 0),
          cash_minor_used  INTEGER NOT NULL DEFAULT 0 CHECK (cash_minor_used >= 0),
          account_id       INTEGER REFERENCES accounts(id) ON DELETE SET NULL,
          tx_id            INTEGER REFERENCES transactions(id) ON DELETE SET NULL,
          points_ledger_id INTEGER REFERENCES points_ledger(id) ON DELETE SET NULL,
          note             TEXT,
          redeemed_at      TEXT    NOT NULL DEFAULT (datetime('now'))
      );
    ''');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_gifts_active ON gifts(is_active, sort_order, id);');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_gift_redemptions_child ON gift_redemptions(child_id, redeemed_at DESC);',
    );
    await _seedSampleGifts(db);
  }

  Future<void> _seedSampleGifts(Database db) async {
    final count = Sqflite.firstIntValue(
          await db.rawQuery('SELECT COUNT(*) FROM gifts'),
        ) ??
        0;
    if (count > 0) return;
    final samples = [
      {
        'name': '冰淇淋',
        'emoji': '🍦',
        'description': '周末出门买一支喜欢的冰淇淋',
        'points_cost': 10,
        'cash_minor_cost': 800,
        'stock': -1,
        'sort_order': 10,
      },
      {
        'name': '新绘本',
        'emoji': '📖',
        'description': '选一本喜欢的绘本或故事书',
        'points_cost': 30,
        'cash_minor_cost': 2500,
        'stock': -1,
        'sort_order': 20,
      },
      {
        'name': '乐高小盒',
        'emoji': '🧱',
        'description': '一个小盒乐高积木',
        'points_cost': 80,
        'cash_minor_cost': 5900,
        'stock': 5,
        'sort_order': 30,
      },
      {
        'name': '电影票',
        'emoji': '🎬',
        'description': '和爸爸妈妈一起去看一场电影',
        'points_cost': 50,
        'cash_minor_cost': 4000,
        'stock': -1,
        'sort_order': 40,
      },
      {
        'name': '零花钱日',
        'emoji': '🧧',
        'description': '额外一天小额零花（由家长兑现）',
        'points_cost': 20,
        'cash_minor_cost': 0,
        'stock': -1,
        'sort_order': 50,
      },
      {
        'name': '公园野餐',
        'emoji': '🧺',
        'description': '周末去公园野餐半日',
        'points_cost': 0,
        'cash_minor_cost': 3000,
        'stock': -1,
        'sort_order': 60,
      },
    ];
    for (final g in samples) {
      await db.insert('gifts', g);
    }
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

      // 3. 真实清晰的股票/ETF 字典（代码 + 名称 + 市场 + 币种 + 大白话买入理由）
      final cnyId = await txn.insert('assets', {'symbol': 'CNY', 'name': '人民币现金', 'asset_type': 'CASH', 'market': 'NONE', 'currency': 'CNY'});
      final etf300Id = await txn.insert('assets', {
        'symbol': '510300', 'name': '沪深300ETF', 'asset_type': 'ETF', 'market': 'CN_A', 'currency': 'CNY',
        'thesis_note': '一次买下中国最会赚钱的 300 家大公司，陪它们一起慢慢长大',
      });
      final maotaiId = await txn.insert('assets', {
        'symbol': '600519', 'name': '贵州茅台', 'asset_type': 'STOCK', 'market': 'CN_A', 'currency': 'CNY',
        'thesis_note': '大家过年团聚都会想起的老字号，品牌护城河很深',
      });
      final ndxId = await txn.insert('assets', {
        'symbol': '513100', 'name': '纳指ETF', 'asset_type': 'ETF', 'market': 'CN_A', 'currency': 'CNY',
        'thesis_note': '全世界最爱搞科技创新的 100 家大公司大礼包',
      });
      await txn.insert('assets', {
        'symbol': '00700', 'name': '腾讯控股', 'asset_type': 'STOCK', 'market': 'HK', 'currency': 'HKD',
        'thesis_note': '大家每天聊天、听歌和玩游戏都会用到的好生意',
      });
      await txn.insert('assets', {
        'symbol': 'VOO', 'name': '标普500ETF', 'asset_type': 'ETF', 'market': 'US', 'currency': 'USD',
        'thesis_note': '把鸡蛋放进全球 500 个大篮子里，稳稳当当滚雪球',
      });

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
        'tx_type': 'DIVIDEND', 'amount_minor': 6800, 'currency': 'CNY', 'tx_date': '2026-06-15',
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
        'tx_type': 'DIVIDEND', 'amount_minor': 5600, 'currency': 'CNY', 'tx_date': '2026-07-01',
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

      // 9. 心愿罐（区分 ASSET 会生钱 / CONSUMPTION 纯消耗）
      await txn.insert('goals', {
        'child_id': leleId, 'title': '再攒 100 份沪深300ETF', 'goal_kind': 'ASSET',
        'target_amount_minor': 41000, 'saved_amount_minor': 26000,
        'currency': 'CNY', 'linked_account_id': leleBroker, 'status': 'ACTIVE',
      });
      await txn.insert('goals', {
        'child_id': leleId, 'title': '骑着新自行车去公园', 'goal_kind': 'CONSUMPTION',
        'target_amount_minor': 100000, 'saved_amount_minor': 68000,
        'currency': 'CNY', 'linked_account_id': lelePocket, 'status': 'ACTIVE',
      });
      await txn.insert('goals', {
        'child_id': ananId, 'title': '一套超级绘本故事书', 'goal_kind': 'CONSUMPTION',
        'target_amount_minor': 50000, 'saved_amount_minor': 24000,
        'currency': 'CNY', 'linked_account_id': ananPocket, 'status': 'ACTIVE',
      });

      // 10. 示例小借条（乐乐 1 张进行中，安安 0 负债示范）
      await txn.insert('liabilities', {
        'child_id': leleId,
        'title': '向爸妈预支乐高城堡',
        'principal_minor': 20000,
        'repaid_minor': 5000,
        'rate_bps': 0,
        'currency': 'CNY',
        'status': 'ACTIVE',
        'note': '约定用下半年零花钱慢慢还清',
      });

      // 11. 默认积分兑换比例（1 积分 = ¥1.00 = 100 分）与示例奖励积分
      await txn.insert(
        'app_settings',
        {'key': 'points_rate_minor', 'value': '100'},
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
      await txn.insert('points_ledger', {
        'child_id': leleId, 'points_delta': 2, 'category': 'CHORE',
        'note': '帮妈妈收拾玩具和绘本', 'tx_date': '2026-12-10',
      });
      await txn.insert('points_ledger', {
        'child_id': leleId, 'points_delta': 5, 'category': 'HOMEWORK',
        'note': '提前完成数学作业', 'tx_date': '2026-12-12',
      });
      await txn.insert('points_ledger', {
        'child_id': leleId, 'points_delta': 10, 'category': 'GOOD_GRADE',
        'note': '单元测试拿了满分', 'tx_date': '2026-12-15',
      });
      await txn.insert('points_ledger', {
        'child_id': leleId, 'points_delta': 8, 'category': 'TEACHER_PRAISE',
        'note': '主动帮同学打扫教室被老师表扬', 'tx_date': '2026-12-17',
      });
      await txn.insert('points_ledger', {
        'child_id': ananId, 'points_delta': 2, 'category': 'CHORE',
        'note': '自己叠好小被子', 'tx_date': '2026-12-11',
      });
      await txn.insert('points_ledger', {
        'child_id': ananId, 'points_delta': 5, 'category': 'TEACHER_PRAISE',
        'note': '幼儿园得到小红花表扬', 'tx_date': '2026-12-16',
      });
    });
  }
}
