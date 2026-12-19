import 'dart:convert';
import 'package:sqflite/sqflite.dart';
import '../models/ledger_models.dart';
import 'app_database.dart';

/// 备份 JSON 解析预览摘要（用于导入前二次确认）
class BackupPreview {
  const BackupPreview({
    required this.schemaVersion,
    required this.app,
    required this.exportedAt,
    required this.counts,
    required this.tables,
  });

  final int schemaVersion;
  final String app;
  final String exportedAt;
  final Map<String, int> counts;
  final Map<String, List<Map<String, Object?>>> tables;

  int get childrenCount => counts['children'] ?? tables['children']?.length ?? 0;
  int get txCount => counts['transactions'] ?? tables['transactions']?.length ?? 0;
  int get assetCount => counts['assets'] ?? tables['assets']?.length ?? 0;
  int get goalCount => counts['goals'] ?? tables['goals']?.length ?? 0;
}

/// V2.4 多孩隔离账本仓库（支持删除单孩、期初/赠与持仓不扣现金、清空演示数据、JSON 备份导出导入）
class LedgerRepository {
  LedgerRepository(this._appDb);
  final AppDatabase _appDb;

  /// 外键正序（父表 -> 子表）
  static const List<String> _backupTableOrder = [
    'children',
    'accounts',
    'assets',
    'red_envelope_sources',
    'transactions',
    'trade_details',
    'asset_prices',
    'fx_rates',
    'goals',
  ];

  static const int currentBackupSchemaVersion = 1;
  static const String backupAppId = 'kids_red_envelope';

  Future<void> _dropProtectionTriggers(Transaction txn) async {
    await txn.execute('DROP TRIGGER IF EXISTS trg_tx_no_hard_delete_confirmed;');
    await txn.execute('DROP TRIGGER IF EXISTS trg_tx_no_mutate_confirmed;');
  }

  Future<void> _recreateProtectionTriggers(Transaction txn) async {
    await txn.execute('''
      CREATE TRIGGER IF NOT EXISTS trg_tx_no_hard_delete_confirmed
      BEFORE DELETE ON transactions
      WHEN OLD.approval_status = 'confirmed'
      BEGIN
          SELECT RAISE(ABORT, '已确认流水禁止硬删除，请插入冲正记录(reversal_of_tx_id)');
      END;
    ''');
    await txn.execute('''
      CREATE TRIGGER IF NOT EXISTS trg_tx_no_mutate_confirmed
      BEFORE UPDATE OF amount_minor, currency, account_id, child_id, tx_type, tx_date, approval_status ON transactions
      WHEN OLD.approval_status = 'confirmed'
      BEGIN
          SELECT RAISE(ABORT, '已确认流水核心账务字段不可修改，请插入冲正记录');
      END;
    ''');
  }

  /// 导出全部 9 张表为版本化 JSON 字符串
  Future<String> exportBackupJson() async {
    final db = await _appDb.database;
    final tables = <String, List<Map<String, Object?>>>{};
    final counts = <String, int>{};

    for (final table in _backupTableOrder) {
      final rows = await db.query(table, orderBy: 'id ASC');
      tables[table] = rows;
      counts[table] = rows.length;
    }

    final payload = <String, Object?>{
      'schema_version': currentBackupSchemaVersion,
      'app': backupAppId,
      'exported_at': DateTime.now().toIso8601String(),
      'counts': counts,
      'tables': tables,
    };

    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  /// 校验并解析备份 JSON，返回摘要用于 UI 二次确认
  BackupPreview parseBackupJson(String rawJson) {
    final Object? decoded;
    try {
      decoded = jsonDecode(rawJson);
    } on FormatException {
      throw const FormatException('备份文件不是有效的 JSON 格式');
    }

    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('备份文件结构错误：根节点必须是 JSON 对象');
    }

    final rawTables = decoded['tables'];
    if (rawTables is! Map<String, dynamic>) {
      throw const FormatException('备份文件缺少 tables 数据块');
    }

    final parsedTables = <String, List<Map<String, Object?>>>{};
    final counts = <String, int>{};
    for (final table in _backupTableOrder) {
      if (!rawTables.containsKey(table)) {
        throw FormatException('备份文件缺少核心表：$table');
      }
      final rawRows = rawTables[table];
      if (rawRows is! List) {
        throw FormatException('备份表 $table 格式错误，应为数组');
      }
      final rows = <Map<String, Object?>>[];
      for (final item in rawRows) {
        if (item is! Map) {
          throw FormatException('备份表 $table 中存在非对象记录');
        }
        rows.add(Map<String, Object?>.from(item));
      }
      parsedTables[table] = rows;
      counts[table] = rows.length;
    }

    final rawSchemaVersion = decoded['schema_version'];
    final schemaVersion = rawSchemaVersion is int
        ? rawSchemaVersion
        : (rawSchemaVersion is num ? rawSchemaVersion.toInt() : 1);
    final app = decoded['app']?.toString() ?? backupAppId;
    final exportedAt = decoded['exported_at']?.toString() ?? '';

    return BackupPreview(
      schemaVersion: schemaVersion,
      app: app,
      exportedAt: exportedAt,
      counts: counts,
      tables: parsedTables,
    );
  }

  /// 在单个 SQLite 事务内恢复备份：移除触发器 -> 逆序清空 -> 正序原样插入（保留所有原始 ID）-> 重建触发器
  Future<BackupPreview> importBackupJson(String rawJson) async {
    final preview = parseBackupJson(rawJson);
    final db = await _appDb.database;

    await db.transaction((txn) async {
      await _dropProtectionTriggers(txn);

      for (final table in _backupTableOrder.reversed) {
        if (table == 'transactions') {
          // 自引用外键 reversal_of_tx_id 为 ON DELETE RESTRICT：必须先删冲正单，再删普通流水
          await txn.delete('transactions', where: 'reversal_of_tx_id IS NOT NULL');
        }
        await txn.delete(table);
      }

      for (final table in _backupTableOrder) {
        var rows = preview.tables[table] ?? const [];
        if (rows.isEmpty) continue;

        if (table == 'transactions') {
          final normalRows = rows.where((r) => r['reversal_of_tx_id'] == null).toList();
          final reversalRows = rows.where((r) => r['reversal_of_tx_id'] != null).toList();
          rows = [...normalRows, ...reversalRows];
        }

        for (final row in rows) {
          await txn.insert(table, row);
        }
      }

      await _recreateProtectionTriggers(txn);
    });

    return preview;
  }

  Future<List<ChildProfile>> listChildren() async {
    final db = await _appDb.database;
    final rows = await db.query('children', orderBy: 'id ASC');
    return rows.map(ChildProfile.fromMap).toList();
  }

  Future<int> addChild({
    required String name,
    required String avatarKey,
    required String themeColor,
    required DateTime birthDate,
    String defaultCurrency = 'CNY',
  }) async {
    final db = await _appDb.database;
    final birthStr = _isoDate(birthDate);
    final handoverDate = DateTime(birthDate.year + 18, birthDate.month, birthDate.day);
    final handoverStr = _isoDate(handoverDate);

    return db.transaction((txn) async {
      final childId = await txn.insert('children', {
        'name': name.trim(),
        'avatar_key': avatarKey,
        'theme_color': themeColor,
        'birth_date': birthStr,
        'handover_date': handoverStr,
        'default_currency': defaultCurrency,
      });
      await txn.insert('accounts', {'child_id': childId, 'name': '现金口袋', 'account_type': 'CASH_POCKET', 'currency': defaultCurrency});
      await txn.insert('accounts', {'child_id': childId, 'name': '儿童成长卡', 'account_type': 'BANK_DEMAND', 'currency': defaultCurrency});
      await txn.insert('accounts', {'child_id': childId, 'name': '代持券商户', 'account_type': 'BROKERAGE', 'currency': defaultCurrency});
      return childId;
    });
  }

  /// 删除单个孩子及其名下全部账户、流水、持仓和心愿（不影响其他孩子、亲友标签与公共标的字典）
  Future<void> deleteChild(int childId) async {
    final db = await _appDb.database;
    await db.transaction((txn) async {
      await _dropProtectionTriggers(txn);

      // 1. 删除该孩子的交易明细
      await txn.execute(
        'DELETE FROM trade_details WHERE tx_id IN (SELECT id FROM transactions WHERE child_id = ?);',
        [childId],
      );
      // 2. 先删冲正单，再删普通流水，避免自引用外键 reversal_of_tx_id 拦截
      await txn.delete(
        'transactions',
        where: 'child_id = ? AND reversal_of_tx_id IS NOT NULL',
        whereArgs: [childId],
      );
      await txn.delete('transactions', where: 'child_id = ?', whereArgs: [childId]);
      // 3. 删除心愿、账户和孩子档案
      await txn.delete('goals', where: 'child_id = ?', whereArgs: [childId]);
      await txn.delete('accounts', where: 'child_id = ?', whereArgs: [childId]);
      await txn.delete('children', where: 'id = ?', whereArgs: [childId]);

      await _recreateProtectionTriggers(txn);
    });
  }

  /// 清空全部演示数据，保留 CNY 现金字典与基础亲友标签，并在同事务内重建防硬删双触发器
  Future<void> clearDemoData() async {
    final db = await _appDb.database;
    await db.transaction((txn) async {
      await _dropProtectionTriggers(txn);

      await txn.delete('trade_details');
      // 自引用外键 reversal_of_tx_id 为 ON DELETE RESTRICT：必须先删冲正单，再删普通流水
      await txn.delete('transactions', where: 'reversal_of_tx_id IS NOT NULL');
      await txn.delete('transactions');
      await txn.delete('goals');
      await txn.delete('asset_prices');
      await txn.delete('fx_rates');
      await txn.delete('accounts');
      await txn.delete('children');
      await txn.execute("DELETE FROM assets WHERE NOT (asset_type = 'CASH' AND symbol = 'CNY');");

      await _recreateProtectionTriggers(txn);
    });
  }

  Future<int> addAsset({
    required String symbol,
    required String name,
    required String assetType,
    required String market,
    required String currency,
  }) async {
    final db = await _appDb.database;
    final normSymbol = symbol.trim().toUpperCase();
    final normName = name.trim();
    final existing = await db.query(
      'assets',
      where: 'market = ? AND symbol = ?',
      whereArgs: [market, normSymbol],
      limit: 1,
    );
    if (existing.isNotEmpty) return existing.first['id'] as int;
    return db.insert('assets', {
      'symbol': normSymbol,
      'name': normName,
      'asset_type': assetType,
      'market': market,
      'currency': currency,
      'price_scale': MoneyMath.priceScale,
      'qty_scale': MoneyMath.qtyScale,
      'is_active': 1,
    });
  }

  /// 新增股票/ETF 标的，并可选在同事务内写入初始持仓、成本价、现价与“是否扣减孩子现金”开关
  Future<int> addAssetWithOptionalPosition({
    required String symbol,
    required String name,
    required String assetType,
    required String market,
    required String currency,
    int? childId,
    int? accountId,
    int? qtyScaled,
    int? costPriceScaled,
    int? currentPriceScaled,
    int feeMinor = 0,
    bool deductCash = false,
    String operatorName = '家长',
  }) async {
    final db = await _appDb.database;
    final normSymbol = symbol.trim().toUpperCase();
    final normName = name.trim();
    final now = DateTime.now();
    final today = _isoDate(now);

    return db.transaction((txn) async {
      final existing = await txn.query(
        'assets',
        where: 'market = ? AND symbol = ?',
        whereArgs: [market, normSymbol],
        limit: 1,
      );
      final int assetId;
      if (existing.isNotEmpty) {
        assetId = existing.first['id'] as int;
      } else {
        assetId = await txn.insert('assets', {
          'symbol': normSymbol,
          'name': normName,
          'asset_type': assetType,
          'market': market,
          'currency': currency,
          'price_scale': MoneyMath.priceScale,
          'qty_scale': MoneyMath.qtyScale,
          'is_active': 1,
        });
      }

      if (childId != null && qtyScaled != null && qtyScaled > 0 && costPriceScaled != null && costPriceScaled >= 0) {
        int resolvedAccountId;
        if (accountId != null) {
          resolvedAccountId = accountId;
        } else {
          final accRows = await txn.query(
            'accounts',
            where: 'child_id = ? AND is_archived = 0',
            whereArgs: [childId],
            orderBy: "CASE WHEN account_type = 'BROKERAGE' THEN 0 ELSE 1 END, id ASC",
            limit: 1,
          );
          if (accRows.isEmpty) {
            throw StateError('该孩子暂无可用账户');
          }
          resolvedAccountId = accRows.first['id'] as int;
        }

        final principal = MoneyMath.tradePrincipalMinor(qtyScaled: qtyScaled, priceScaled: costPriceScaled);
        final cashDelta = deductCash ? -(principal + feeMinor) : 0;
        final label = '$normSymbol · $normName';
        final note = deductCash ? label : '$label 期初/赠与持仓（不扣现金）';

        final txId = await txn.insert('transactions', {
          'child_id': childId,
          'account_id': resolvedAccountId,
          'asset_id': assetId,
          'tx_type': 'BUY',
          'amount_minor': cashDelta,
          'currency': currency,
          'tx_date': today,
          'approval_status': 'confirmed',
          'confirmed_by': operatorName,
          'confirmed_at': now.toIso8601String(),
          'sticker_or_note': note,
        });
        await txn.insert('trade_details', {
          'tx_id': txId,
          'asset_id': assetId,
          'trade_action': 'BUY',
          'qty_scaled': qtyScaled.abs(),
          'price_scaled': costPriceScaled,
          'fee_minor': feeMinor,
          'currency': currency,
        });

        final effectiveClose = (currentPriceScaled != null && currentPriceScaled > 0)
            ? currentPriceScaled
            : costPriceScaled;
        await txn.rawInsert('''
          INSERT INTO asset_prices (asset_id, price_scaled, currency, source, price_date)
          VALUES (?, ?, ?, 'MANUAL', ?)
          ON CONFLICT(asset_id, price_date, source)
          DO UPDATE SET price_scaled = excluded.price_scaled, updated_at = datetime('now')
        ''', [assetId, effectiveClose, currency, today]);
      } else if (currentPriceScaled != null && currentPriceScaled > 0) {
        await txn.rawInsert('''
          INSERT INTO asset_prices (asset_id, price_scaled, currency, source, price_date)
          VALUES (?, ?, ?, 'MANUAL', ?)
          ON CONFLICT(asset_id, price_date, source)
          DO UPDATE SET price_scaled = excluded.price_scaled, updated_at = datetime('now')
        ''', [assetId, currentPriceScaled, currency, today]);
      }

      return assetId;
    });
  }

  Future<List<AccountInfo>> listAccounts(int childId) async {
    final db = await _appDb.database;
    final rows = await db.query(
      'accounts',
      where: 'child_id = ? AND is_archived = 0',
      whereArgs: [childId],
      orderBy: 'id ASC',
    );
    return rows.map(AccountInfo.fromMap).toList();
  }

  Future<List<AssetInfo>> listTradableAssets() async {
    final db = await _appDb.database;
    final rows = await db.query(
      'assets',
      where: "asset_type IN ('STOCK','ETF') AND is_active = 1",
      orderBy: 'asset_type DESC, symbol ASC',
    );
    return rows.map(AssetInfo.fromMap).toList();
  }

  Future<List<SourceTag>> listSources() async {
    final db = await _appDb.database;
    final rows = await db.query('red_envelope_sources', orderBy: 'sort_order ASC, id ASC');
    return rows.map(SourceTag.fromMap).toList();
  }

  Future<int?> _findCashAssetId(String currency) async {
    final db = await _appDb.database;
    final rows = await db.query(
      'assets',
      columns: ['id'],
      where: "asset_type = 'CASH' AND symbol = ?",
      whereArgs: [currency],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first['id'] as int;
  }

  Future<int> recordRedEnvelope({
    required int childId,
    required int accountId,
    required int amountMinor,
    required String txType,
    int? sourceId,
    String? stickerOrNote,
    bool requireParentApproval = true,
    String currency = 'CNY',
  }) async {
    final db = await _appDb.database;
    final cashAssetId = await _findCashAssetId(currency);
    final now = DateTime.now();
    final signed = txType == 'EXPENSE' ? -amountMinor.abs() : amountMinor.abs();
    return db.insert('transactions', {
      'child_id': childId,
      'account_id': accountId,
      'asset_id': cashAssetId,
      'source_id': sourceId,
      'tx_type': txType,
      'amount_minor': signed,
      'currency': currency,
      'tx_date': _isoDate(now),
      'approval_status': requireParentApproval ? 'pending_parent' : 'confirmed',
      'confirmed_by': requireParentApproval ? null : '家长直录',
      'confirmed_at': requireParentApproval ? null : now.toIso8601String(),
      'sticker_or_note': stickerOrNote,
    });
  }

  Future<void> reviewTransaction({
    required int txId,
    required bool approve,
    required String operatorName,
  }) async {
    final db = await _appDb.database;
    await db.update(
      'transactions',
      {
        'approval_status': approve ? 'confirmed' : 'rejected',
        'confirmed_by': operatorName,
        'confirmed_at': DateTime.now().toIso8601String(),
      },
      where: "id = ? AND approval_status = 'pending_parent'",
      whereArgs: [txId],
    );
  }

  Future<int> reverseTransaction({
    required int originalTxId,
    required String reason,
    required String operatorName,
  }) async {
    final db = await _appDb.database;
    return db.transaction((txn) async {
      final origRows = await txn.query('transactions', where: 'id = ?', whereArgs: [originalTxId], limit: 1);
      if (origRows.isEmpty) throw StateError('未找到原始流水 #$originalTxId');
      final orig = origRows.first;
      if (orig['approval_status'] != 'confirmed') throw StateError('仅已确认流水需要冲正');
      if (orig['tx_type'] == 'REVERSAL') throw StateError('冲正单不可再次冲正');

      final now = DateTime.now();
      final revId = await txn.insert('transactions', {
        'child_id': orig['child_id'],
        'account_id': orig['account_id'],
        'asset_id': orig['asset_id'],
        'source_id': orig['source_id'],
        'tx_type': 'REVERSAL',
        'amount_minor': -(orig['amount_minor'] as int),
        'currency': orig['currency'],
        'fx_rate_scaled': orig['fx_rate_scaled'],
        'tx_date': _isoDate(now),
        'approval_status': 'confirmed',
        'confirmed_by': operatorName,
        'confirmed_at': now.toIso8601String(),
        'reversal_of_tx_id': originalTxId,
        'reversal_reason': reason.trim().isEmpty ? '家长冲正' : reason.trim(),
      });

      final tradeRows = await txn.query('trade_details', where: 'tx_id = ?', whereArgs: [originalTxId], limit: 1);
      if (tradeRows.isNotEmpty) {
        final tr = tradeRows.first;
        await txn.insert('trade_details', {
          'tx_id': revId,
          'asset_id': tr['asset_id'],
          'trade_action': 'REVERSAL',
          'qty_scaled': -(tr['qty_scaled'] as int),
          'price_scaled': tr['price_scaled'],
          'fee_minor': 0,
          'currency': tr['currency'],
        });
      }
      return revId;
    });
  }

  Future<int> recordTrade({
    required int childId,
    required int brokerageAccountId,
    required int assetId,
    required bool isBuy,
    required int qtyScaled,
    required int priceScaled,
    int? currentPriceScaled,
    int feeMinor = 0,
    bool deductCash = true,
    String currency = 'CNY',
    String operatorName = '家长',
    String? note,
  }) async {
    final db = await _appDb.database;
    final principal = MoneyMath.tradePrincipalMinor(qtyScaled: qtyScaled, priceScaled: priceScaled);
    final cashDelta = deductCash
        ? (isBuy ? -(principal + feeMinor) : (principal - feeMinor))
        : 0;
    final now = DateTime.now();
    final today = _isoDate(now);
    final effectiveNote = deductCash
        ? note
        : ((note == null || note.trim().isEmpty)
            ? '期初/赠与持仓（不扣现金）'
            : '$note 期初/赠与持仓（不扣现金）');

    return db.transaction((txn) async {
      final txId = await txn.insert('transactions', {
        'child_id': childId,
        'account_id': brokerageAccountId,
        'asset_id': assetId,
        'tx_type': isBuy ? 'BUY' : 'SELL',
        'amount_minor': cashDelta,
        'currency': currency,
        'tx_date': today,
        'approval_status': 'confirmed',
        'confirmed_by': operatorName,
        'confirmed_at': now.toIso8601String(),
        'sticker_or_note': effectiveNote,
      });
      await txn.insert('trade_details', {
        'tx_id': txId,
        'asset_id': assetId,
        'trade_action': isBuy ? 'BUY' : 'SELL',
        'qty_scaled': isBuy ? qtyScaled.abs() : -qtyScaled.abs(),
        'price_scaled': priceScaled,
        'fee_minor': feeMinor,
        'currency': currency,
      });
      if (currentPriceScaled != null && currentPriceScaled > 0) {
        await txn.rawInsert('''
          INSERT INTO asset_prices (asset_id, price_scaled, currency, source, price_date)
          VALUES (?, ?, ?, 'MANUAL', ?)
          ON CONFLICT(asset_id, price_date, source)
          DO UPDATE SET price_scaled = excluded.price_scaled, updated_at = datetime('now')
        ''', [assetId, currentPriceScaled, currency, today]);
      }
      return txId;
    });
  }

  Future<int> recordDividend({
    required int childId,
    required int accountId,
    required int assetId,
    required int amountMinor,
    String currency = 'CNY',
    String operatorName = '家长',
    String? note,
  }) async {
    final db = await _appDb.database;
    final now = DateTime.now();
    return db.insert('transactions', {
      'child_id': childId,
      'account_id': accountId,
      'asset_id': assetId,
      'tx_type': 'DIVIDEND',
      'amount_minor': amountMinor.abs(),
      'currency': currency,
      'tx_date': _isoDate(now),
      'approval_status': 'confirmed',
      'confirmed_by': operatorName,
      'confirmed_at': now.toIso8601String(),
      'sticker_or_note': note ?? '分红',
    });
  }

  Future<void> upsertAssetPrice({
    required int assetId,
    required int priceScaled,
    String currency = 'CNY',
  }) async {
    final db = await _appDb.database;
    final today = _isoDate(DateTime.now());
    await db.rawInsert('''
      INSERT INTO asset_prices (asset_id, price_scaled, currency, source, price_date)
      VALUES (?, ?, ?, 'MANUAL', ?)
      ON CONFLICT(asset_id, price_date, source)
      DO UPDATE SET price_scaled = excluded.price_scaled, updated_at = datetime('now')
    ''', [assetId, priceScaled, currency, today]);
  }

  Future<int> addGoal({
    required int childId,
    required String title,
    required int targetMinor,
    int savedMinor = 0,
    String currency = 'CNY',
  }) async {
    final db = await _appDb.database;
    return db.insert('goals', {
      'child_id': childId,
      'title': title.trim(),
      'target_amount_minor': targetMinor,
      'saved_amount_minor': savedMinor,
      'currency': currency,
      'status': 'ACTIVE',
    });
  }

  Future<List<LedgerTxItem>> getPending({int? childId}) async {
    final db = await _appDb.database;
    final whereClause = childId == null
        ? "t.approval_status = 'pending_parent'"
        : "t.approval_status = 'pending_parent' AND t.child_id = ?";
    final args = childId == null ? <Object>[] : <Object>[childId];
    final rows = await db.rawQuery('''
      SELECT t.id, t.child_id, c.name AS child_name, t.tx_type, t.amount_minor, t.currency,
             t.tx_date, a.name AS account_name, t.approval_status,
             s.name AS source_name,
             ast.symbol AS asset_symbol, ast.name AS asset_name, ast.asset_type AS asset_type,
             t.sticker_or_note, t.confirmed_by,
             t.reversal_of_tx_id, t.reversal_reason, 0 AS is_reversed
      FROM transactions t
      JOIN children c ON c.id = t.child_id
      JOIN accounts a ON a.id = t.account_id
      LEFT JOIN red_envelope_sources s ON s.id = t.source_id
      LEFT JOIN assets ast ON ast.id = t.asset_id
      WHERE $whereClause
      ORDER BY t.created_at ASC
    ''', args);
    return rows.map(_mapTx).toList();
  }

  Future<List<LedgerTxItem>> getConfirmedTransactions({int? childId, int limit = 25}) async {
    final db = await _appDb.database;
    final whereClause = childId == null
        ? "t.approval_status = 'confirmed'"
        : "t.approval_status = 'confirmed' AND t.child_id = ?";
    final args = childId == null ? <Object>[limit] : <Object>[childId, limit];
    final rows = await db.rawQuery('''
      SELECT t.id, t.child_id, c.name AS child_name, t.tx_type, t.amount_minor, t.currency,
             t.tx_date, a.name AS account_name, t.approval_status,
             s.name AS source_name,
             ast.symbol AS asset_symbol, ast.name AS asset_name, ast.asset_type AS asset_type,
             t.sticker_or_note, t.confirmed_by,
             t.reversal_of_tx_id, t.reversal_reason,
             EXISTS (
               SELECT 1 FROM transactions r
               WHERE r.reversal_of_tx_id = t.id AND r.approval_status = 'confirmed'
             ) AS is_reversed
      FROM transactions t
      JOIN children c ON c.id = t.child_id
      JOIN accounts a ON a.id = t.account_id
      LEFT JOIN red_envelope_sources s ON s.id = t.source_id
      LEFT JOIN assets ast ON ast.id = t.asset_id
      WHERE $whereClause
      ORDER BY t.id DESC
      LIMIT ?
    ''', args);
    return rows.map(_mapTx).toList();
  }

  Future<ChildOverview> getOverview(int childId) async {
    final db = await _appDb.database;
    final childRows = await db.query('children', where: 'id = ?', whereArgs: [childId], limit: 1);
    final child = ChildProfile.fromMap(childRows.first);

    final cashRows = await db.rawQuery(
      "SELECT COALESCE(SUM(amount_minor), 0) AS v FROM transactions WHERE child_id = ? AND approval_status = 'confirmed'",
      [childId],
    );
    final cashMinor = (cashRows.first['v'] as num?)?.toInt() ?? 0;

    final divRows = await db.rawQuery(
      "SELECT COALESCE(SUM(amount_minor), 0) AS v FROM transactions WHERE child_id = ? AND tx_type = 'DIVIDEND' AND approval_status = 'confirmed'",
      [childId],
    );
    final totalDividendMinor = (divRows.first['v'] as num?)?.toInt() ?? 0;

    final pendingRows = await db.rawQuery(
      "SELECT COUNT(*) AS v FROM transactions WHERE child_id = ? AND approval_status = 'pending_parent'",
      [childId],
    );
    final pendingCount = (pendingRows.first['v'] as num?)?.toInt() ?? 0;

    final holdingRows = await db.rawQuery('''
      WITH latest_price AS (
        SELECT ap.asset_id, ap.price_scaled, ap.price_date
        FROM asset_prices ap
        WHERE ap.id = (
          SELECT id FROM asset_prices p2
          WHERE p2.asset_id = ap.asset_id
          ORDER BY p2.price_date DESC, p2.id DESC LIMIT 1
        )
      ),
      div_sum AS (
        SELECT asset_id, SUM(amount_minor) AS dividend_minor
        FROM transactions
        WHERE child_id = ? AND tx_type = 'DIVIDEND' AND approval_status = 'confirmed'
        GROUP BY asset_id
      )
      SELECT ast.id AS asset_id, ast.symbol, ast.name, ast.asset_type, ast.market, ast.currency,
             SUM(td.qty_scaled) AS net_qty_scaled,
             SUM(CASE WHEN td.trade_action = 'BUY'
                      THEN ROUND(td.qty_scaled * 1.0 * td.price_scaled / 100000000.0) + td.fee_minor
                      ELSE 0 END) AS cost_minor,
             COALESCE(lp.price_scaled, 0) AS close_price_scaled,
             COALESCE(lp.price_date, '') AS price_date,
             CAST(ROUND(SUM(td.qty_scaled) * 1.0 * COALESCE(lp.price_scaled, 0) / 100000000.0) AS INTEGER) AS mv_minor,
             COALESCE(d.dividend_minor, 0) AS dividend_minor
      FROM trade_details td
      JOIN transactions t ON t.id = td.tx_id
      JOIN assets ast ON ast.id = td.asset_id
      LEFT JOIN latest_price lp ON lp.asset_id = td.asset_id
      LEFT JOIN div_sum d ON d.asset_id = td.asset_id
      WHERE t.child_id = ? AND t.approval_status = 'confirmed'
        AND NOT EXISTS (
          SELECT 1 FROM transactions r
          WHERE r.reversal_of_tx_id = t.id AND r.approval_status = 'confirmed'
        )
      GROUP BY ast.id
      HAVING SUM(td.qty_scaled) > 0
      ORDER BY mv_minor DESC
    ''', [childId, childId]);

    var stockMinor = 0;
    var etfMinor = 0;
    var totalGrowth = 0;
    final holdings = holdingRows.map((row) {
      final mv = (row['mv_minor'] as num?)?.toInt() ?? 0;
      final cost = (row['cost_minor'] as num?)?.toInt() ?? 0;
      final type = row['asset_type'] as String;
      if (type == 'STOCK') stockMinor += mv;
      if (type == 'ETF') etfMinor += mv;
      totalGrowth += (mv - cost);
      return HoldingSnapshot(
        assetId: row['asset_id'] as int,
        symbol: row['symbol'] as String,
        name: row['name'] as String,
        assetType: type,
        market: (row['market'] as String?) ?? 'CN_A',
        currency: (row['currency'] as String?) ?? 'CNY',
        netQtyScaled: (row['net_qty_scaled'] as num?)?.toInt() ?? 0,
        costMinor: cost,
        closePriceScaled: (row['close_price_scaled'] as num?)?.toInt() ?? 0,
        priceDate: row['price_date'] as String,
        marketValueMinor: mv,
        dividendMinor: (row['dividend_minor'] as num?)?.toInt() ?? 0,
      );
    }).toList();

    final recentRows = await db.rawQuery('''
      SELECT t.id, t.child_id, c.name AS child_name, t.tx_type, t.amount_minor, t.currency,
             t.tx_date, a.name AS account_name, t.approval_status,
             s.name AS source_name,
             ast.symbol AS asset_symbol, ast.name AS asset_name, ast.asset_type AS asset_type,
             t.sticker_or_note, t.confirmed_by,
             t.reversal_of_tx_id, t.reversal_reason,
             EXISTS (
               SELECT 1 FROM transactions r
               WHERE r.reversal_of_tx_id = t.id AND r.approval_status = 'confirmed'
             ) AS is_reversed
      FROM transactions t
      JOIN children c ON c.id = t.child_id
      JOIN accounts a ON a.id = t.account_id
      LEFT JOIN red_envelope_sources s ON s.id = t.source_id
      LEFT JOIN assets ast ON ast.id = t.asset_id
      WHERE t.child_id = ?
      ORDER BY t.id DESC
      LIMIT 15
    ''', [childId]);

    final goalRows = await db.query('goals', where: 'child_id = ?', whereArgs: [childId], orderBy: 'id ASC');

    return ChildOverview(
      child: child,
      cashMinor: cashMinor,
      stockMinor: stockMinor,
      etfMinor: etfMinor,
      totalDividendMinor: totalDividendMinor,
      totalGrowthMinor: totalGrowth,
      pendingCount: pendingCount,
      recentTransactions: recentRows.map(_mapTx).toList(),
      holdings: holdings,
      goals: goalRows.map(GoalItem.fromMap).toList(),
    );
  }

  Future<FamilyOverview> getAllChildrenOverview() async {
    final children = await listChildren();
    final list = <ChildOverview>[];
    var totalAssets = 0;
    var totalPending = 0;
    for (final c in children) {
      final ov = await getOverview(c.id);
      list.add(ov);
      totalAssets += ov.totalAssetsMinor;
      totalPending += ov.pendingCount;
    }
    return FamilyOverview(
      childrenOverviews: list,
      totalFamilyAssetsMinor: totalAssets,
      totalPendingCount: totalPending,
    );
  }

  LedgerTxItem _mapTx(Map<String, Object?> r) => LedgerTxItem(
        id: r['id'] as int,
        childId: r['child_id'] as int,
        childName: r['child_name'] as String,
        txType: r['tx_type'] as String,
        amountMinor: (r['amount_minor'] as num).toInt(),
        currency: r['currency'] as String,
        txDate: r['tx_date'] as String,
        accountName: r['account_name'] as String,
        approvalStatus: r['approval_status'] as String,
        sourceName: r['source_name'] as String?,
        assetSymbol: r['asset_symbol'] as String?,
        assetName: r['asset_name'] as String?,
        assetType: r['asset_type'] as String?,
        stickerOrNote: r['sticker_or_note'] as String?,
        confirmedBy: r['confirmed_by'] as String?,
        reversalOfTxId: r['reversal_of_tx_id'] as int?,
        reversalReason: r['reversal_reason'] as String?,
        isReversed: ((r['is_reversed'] as num?)?.toInt() ?? 0) == 1,
      );

  String _isoDate(DateTime dt) =>
      '${dt.year.toString().padLeft(4, '0')}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
}
