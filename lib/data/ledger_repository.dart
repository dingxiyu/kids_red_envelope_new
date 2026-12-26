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
  int get liabilityCount => counts['liabilities'] ?? tables['liabilities']?.length ?? 0;
  int get pointsCount => counts['points_ledger'] ?? tables['points_ledger']?.length ?? 0;
}

/// V2.5 多孩隔离账本仓库（10 表、负债与净资产、小股东买入理由、储蓄匹配金、汇率折算、兼容 V2.4 旧备份）
class LedgerRepository {
  LedgerRepository(this._appDb);
  final AppDatabase _appDb;

  /// 外键正序（父表 -> 子表）
  static const List<String> _backupTableOrder = [
    'app_settings',
    'children',
    'accounts',
    'assets',
    'red_envelope_sources',
    'transactions',
    'trade_details',
    'asset_prices',
    'fx_rates',
    'goals',
    'liabilities',
    'points_ledger',
    'gifts',
    'gift_redemptions',
  ];

  /// 必需的核心表（较新表在导入旧备份时允许缺失并视为空数组）
  static const Set<String> _optionalBackupTables = {
    'liabilities',
    'app_settings',
    'points_ledger',
    'gifts',
    'gift_redemptions',
  };

  static const int currentBackupSchemaVersion = 4;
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

  /// 导出全部 10 张表为版本化 JSON 字符串
  Future<String> exportBackupJson() async {
    final db = await _appDb.database;
    final tables = <String, List<Map<String, Object?>>>{};
    final counts = <String, int>{};
    const secretKeys = {'parent_password_hash', 'parent_password_hint'};

    for (final table in _backupTableOrder) {
      final rows = await db.query(table, orderBy: table == 'app_settings' ? 'key ASC' : 'id ASC');
      if (table == 'app_settings') {
        // 家长密码属于本机私密信息，不写入备份文件
        final filtered = rows.where((r) => !secretKeys.contains(r['key']?.toString())).toList();
        tables[table] = filtered;
        counts[table] = filtered.length;
        continue;
      }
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

  /// 校验并解析备份 JSON（兼容 V2.4 的 9 表旧备份：缺失 liabilities 时视为空数组）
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
        if (_optionalBackupTables.contains(table)) {
          parsedTables[table] = const [];
          counts[table] = 0;
          continue;
        }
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

  /// 在单个 SQLite 事务内恢复备份：移除触发器 -> 逆序清空 -> 正序原样插入 -> 重建触发器
  Future<BackupPreview> importBackupJson(String rawJson) async {
    final preview = parseBackupJson(rawJson);
    final db = await _appDb.database;

    await db.transaction((txn) async {
      await _dropProtectionTriggers(txn);

      for (final table in _backupTableOrder.reversed) {
        if (table == 'transactions') {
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
          if (table == 'assets' && !row.containsKey('dividend_yield_bps')) {
            final patched = Map<String, Object?>.from(row);
            patched['dividend_yield_bps'] = 0;
            await txn.insert(table, patched);
          } else {
            await txn.insert(table, row);
          }
        }
      }

      await txn.insert(
        'app_settings',
        {'key': 'points_rate_minor', 'value': '100'},
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
      // 家长密码以本机为准：备份不含密码，恢复后不覆盖已有密码
      final localPwdHash = await txn.query(
        'app_settings', columns: ['value'], where: 'key = ?', whereArgs: ['parent_password_hash'], limit: 1,
      );
      if (localPwdHash.isNotEmpty && localPwdHash.first['value']?.toString().isNotEmpty == true) {
        await txn.insert(
          'app_settings',
          {'key': 'parent_password_hash', 'value': localPwdHash.first['value']},
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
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

  /// 删除单个孩子及其名下全部账户、流水、持仓、心愿和小借条
  Future<void> deleteChild(int childId) async {
    final db = await _appDb.database;
    await db.transaction((txn) async {
      await _dropProtectionTriggers(txn);

      await txn.execute(
        'DELETE FROM trade_details WHERE tx_id IN (SELECT id FROM transactions WHERE child_id = ?);',
        [childId],
      );
      await txn.delete(
        'transactions',
        where: 'child_id = ? AND reversal_of_tx_id IS NOT NULL',
        whereArgs: [childId],
      );
      await txn.delete('transactions', where: 'child_id = ?', whereArgs: [childId]);
      await txn.delete('goals', where: 'child_id = ?', whereArgs: [childId]);
      await txn.delete('gift_redemptions', where: 'child_id = ?', whereArgs: [childId]);
      await txn.delete('points_ledger', where: 'child_id = ?', whereArgs: [childId]);
      await txn.delete('liabilities', where: 'child_id = ?', whereArgs: [childId]);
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
      await txn.delete('gift_redemptions');
      await txn.delete('transactions', where: 'reversal_of_tx_id IS NOT NULL');
      await txn.delete('transactions');
      await txn.delete('goals');
      await txn.delete('points_ledger');
      await txn.delete('liabilities');
      await txn.delete('asset_prices');
      await txn.delete('fx_rates');
      await txn.delete('accounts');
      await txn.delete('children');
      await txn.execute("DELETE FROM assets WHERE NOT (asset_type = 'CASH' AND symbol = 'CNY');");
      // 保留礼物目录，便于清空演示数据后仍可继续兑换演示

      await _recreateProtectionTriggers(txn);
    });
  }

  /// 记一张小借条 / 预支
  Future<int> addLiability({
    required int childId,
    required String title,
    required int principalMinor,
    int rateBps = 0,
    String currency = 'CNY',
    String? dueDate,
    String? note,
  }) async {
    final db = await _appDb.database;
    return db.insert('liabilities', {
      'child_id': childId,
      'title': title.trim(),
      'principal_minor': principalMinor.abs(),
      'repaid_minor': 0,
      'rate_bps': rateBps < 0 ? 0 : rateBps,
      'currency': currency,
      'status': 'ACTIVE',
      'due_date': dueDate,
      'note': note?.trim().isEmpty == true ? null : note?.trim(),
    });
  }

  /// 记录小借条还款（可选是否从孩子现金账户扣除）
  Future<void> repayLiability({
    required int liabilityId,
    required int repayMinor,
    bool deductCash = true,
    int? accountId,
    String operatorName = '家长',
  }) async {
    final db = await _appDb.database;
    final now = DateTime.now();
    await db.transaction((txn) async {
      final rows = await txn.query('liabilities', where: 'id = ?', whereArgs: [liabilityId], limit: 1);
      if (rows.isEmpty) throw StateError('未找到小借条 #$liabilityId');
      final l = rows.first;
      final childId = l['child_id'] as int;
      final principal = (l['principal_minor'] as num).toInt();
      final repaid = ((l['repaid_minor'] as num?)?.toInt() ?? 0);
      final currency = (l['currency'] as String?) ?? 'CNY';
      final title = l['title'] as String;

      final actualRepay = repayMinor.abs().clamp(0, principal - repaid);
      if (actualRepay <= 0) return;

      final newRepaid = repaid + actualRepay;
      final paidOff = newRepaid >= principal;

      await txn.update(
        'liabilities',
        {
          'repaid_minor': newRepaid,
          'status': paidOff ? 'PAID_OFF' : 'ACTIVE',
          'paid_off_at': paidOff ? now.toIso8601String() : null,
        },
        where: 'id = ?',
        whereArgs: [liabilityId],
      );

      if (deductCash) {
        int resolvedAccId;
        if (accountId != null) {
          resolvedAccId = accountId;
        } else {
          final accRows = await txn.query(
            'accounts',
            where: 'child_id = ? AND is_archived = 0',
            whereArgs: [childId],
            orderBy: "CASE WHEN account_type = 'CASH_POCKET' THEN 0 ELSE 1 END, id ASC",
            limit: 1,
          );
          if (accRows.isEmpty) throw StateError('该孩子暂无可用现金账户');
          resolvedAccId = accRows.first['id'] as int;
        }
        final cashAssetRows = await txn.query(
          'assets',
          columns: ['id'],
          where: "asset_type = 'CASH' AND symbol = ?",
          whereArgs: [currency],
          limit: 1,
        );
        final cashAssetId = cashAssetRows.isEmpty ? null : cashAssetRows.first['id'] as int;
        await txn.insert('transactions', {
          'child_id': childId,
          'account_id': resolvedAccId,
          'asset_id': cashAssetId,
          'tx_type': 'EXPENSE',
          'amount_minor': -actualRepay,
          'currency': currency,
          'tx_date': _isoDate(now),
          'approval_status': 'confirmed',
          'confirmed_by': operatorName,
          'confirmed_at': now.toIso8601String(),
          'sticker_or_note': '还小借条 · $title',
        });
      }
    });
  }

  /// 发放爸妈储蓄 / 定投匹配金（复用合法 tx_type = 'INTEREST' 兼容 schema CHECK 约束）
  Future<int> recordSavingsMatch({
    required int childId,
    required int amountMinor,
    String currency = 'CNY',
    String? note,
    String operatorName = '家长',
  }) async {
    final db = await _appDb.database;
    final now = DateTime.now();
    final accRows = await db.query(
      'accounts',
      where: 'child_id = ? AND is_archived = 0',
      whereArgs: [childId],
      orderBy: "CASE WHEN account_type = 'CASH_POCKET' THEN 0 ELSE 1 END, id ASC",
      limit: 1,
    );
    if (accRows.isEmpty) throw StateError('该孩子暂无可用账户');
    final cashAssetId = await _findCashAssetId(currency);
    final label = (note == null || note.trim().isEmpty)
        ? '爸妈储蓄匹配金'
        : '爸妈储蓄匹配金 · ${note.trim()}';
    return db.insert('transactions', {
      'child_id': childId,
      'account_id': accRows.first['id'] as int,
      'asset_id': cashAssetId,
      'tx_type': 'INTEREST',
      'amount_minor': amountMinor.abs(),
      'currency': currency,
      'tx_date': _isoDate(now),
      'approval_status': 'confirmed',
      'confirmed_by': operatorName,
      'confirmed_at': now.toIso8601String(),
      'sticker_or_note': label,
    });
  }

  /// 汇率设置与读取（默认 HKD -> CNY = 0.92, USD -> CNY = 7.20）
  Future<void> upsertFxRate({
    required String baseCurrency,
    String quoteCurrency = 'CNY',
    required int rateScaled,
  }) async {
    final db = await _appDb.database;
    final today = _isoDate(DateTime.now());
    await db.rawInsert('''
      INSERT INTO fx_rates (base_currency, quote_currency, rate_scaled, rate_date, source)
      VALUES (?, ?, ?, ?, 'MANUAL')
      ON CONFLICT(base_currency, quote_currency, rate_date)
      DO UPDATE SET rate_scaled = excluded.rate_scaled, updated_at = datetime('now')
    ''', [baseCurrency, quoteCurrency, rateScaled, today]);
  }

  Future<List<FxRateInfo>> getLatestFxRates() async {
    final db = await _appDb.database;
    final rows = await db.rawQuery('''
      SELECT fr.base_currency, fr.quote_currency, fr.rate_scaled, fr.rate_date
      FROM fx_rates fr
      WHERE fr.quote_currency = 'CNY'
        AND fr.id = (
          SELECT id FROM fx_rates f2
          WHERE f2.base_currency = fr.base_currency AND f2.quote_currency = fr.quote_currency
          ORDER BY f2.rate_date DESC, f2.id DESC LIMIT 1
        )
      ORDER BY fr.base_currency ASC
    ''');
    final map = <String, FxRateInfo>{};
    for (final r in rows) {
      final base = r['base_currency'] as String;
      map[base] = FxRateInfo(
        baseCurrency: base,
        quoteCurrency: r['quote_currency'] as String,
        rateScaled: (r['rate_scaled'] as num).toInt(),
        rateDate: r['rate_date'] as String,
      );
    }
    map.putIfAbsent('HKD', () => const FxRateInfo(baseCurrency: 'HKD', quoteCurrency: 'CNY', rateScaled: 920000, rateDate: '默认'));
    map.putIfAbsent('USD', () => const FxRateInfo(baseCurrency: 'USD', quoteCurrency: 'CNY', rateScaled: 7200000, rateDate: '默认'));
    return [map['HKD']!, map['USD']!];
  }

  Future<Map<String, int>> _fxToCnyMap() async {
    final list = await getLatestFxRates();
    final map = <String, int>{'CNY': MoneyMath.fxScale};
    for (final f in list) {
      map[f.baseCurrency] = f.rateScaled;
    }
    return map;
  }

  Future<int> addAsset({
    required String symbol,
    required String name,
    required String assetType,
    required String market,
    required String currency,
    String? thesisNote,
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
    if (existing.isNotEmpty) {
      final id = existing.first['id'] as int;
      if (thesisNote != null && thesisNote.trim().isNotEmpty) {
        await db.update('assets', {'thesis_note': thesisNote.trim()}, where: 'id = ?', whereArgs: [id]);
      }
      return id;
    }
    return db.insert('assets', {
      'symbol': normSymbol,
      'name': normName,
      'asset_type': assetType,
      'market': market,
      'currency': currency,
      'price_scale': MoneyMath.priceScale,
      'qty_scale': MoneyMath.qtyScale,
      'thesis_note': thesisNote?.trim().isEmpty == true ? null : thesisNote?.trim(),
      'is_active': 1,
    });
  }

  /// 新增股票/ETF 标的，并可选在同事务内写入初始持仓、成本价、现价、买入理由与“是否扣减孩子现金”开关
  Future<int> addAssetWithOptionalPosition({
    required String symbol,
    required String name,
    required String assetType,
    required String market,
    required String currency,
    String? thesisNote,
    int dividendYieldBps = 0,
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
    final cleanThesis = thesisNote?.trim().isEmpty == true ? null : thesisNote?.trim();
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
        final updates = <String, Object?>{};
        if (normName.isNotEmpty) updates['name'] = normName;
        if (cleanThesis != null) updates['thesis_note'] = cleanThesis;
        if (dividendYieldBps >= 0) updates['dividend_yield_bps'] = dividendYieldBps;
        // 允许用「新增标的」表单顺带修正误选的 STOCK/ETF 类型
        final at = assetType.trim().toUpperCase();
        if (at == 'STOCK' || at == 'ETF') {
          final curType = (existing.first['asset_type'] as String?) ?? '';
          if (curType != at && curType != 'CASH') {
            updates['asset_type'] = at;
          }
        }
        if (updates.isNotEmpty) {
          await txn.update('assets', updates, where: 'id = ?', whereArgs: [assetId]);
        }
      } else {
        assetId = await txn.insert('assets', {
          'symbol': normSymbol,
          'name': normName,
          'asset_type': assetType,
          'market': market,
          'currency': currency,
          'price_scale': MoneyMath.priceScale,
          'qty_scale': MoneyMath.qtyScale,
          'thesis_note': cleanThesis,
          'dividend_yield_bps': dividendYieldBps < 0 ? 0 : dividendYieldBps,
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
          if (accRows.isEmpty) throw StateError('该孩子暂无可用账户');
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


  /// 获取所有已保存的非现金股票/ETF 标的模板（含最新收盘价），用于自动补全与快捷回填
  Future<List<SavedStockTemplate>> getSavedStockTemplates() async {
    final db = await _appDb.database;
    final rows = await db.rawQuery('''
      WITH latest_price AS (
        SELECT ap.asset_id, ap.price_scaled
        FROM asset_prices ap
        WHERE ap.id = (
          SELECT id FROM asset_prices p2
          WHERE p2.asset_id = ap.asset_id
          ORDER BY p2.price_date DESC, p2.id DESC LIMIT 1
        )
      )
      SELECT a.id, a.symbol, a.name, a.asset_type, a.market, a.currency,
             a.thesis_note, a.dividend_yield_bps, lp.price_scaled AS latest_price_scaled
      FROM assets a
      LEFT JOIN latest_price lp ON lp.asset_id = a.id
      WHERE a.asset_type != 'CASH' AND a.is_active = 1
      ORDER BY a.id DESC
    ''');
    final dbTemplates = rows.map(SavedStockTemplate.fromMap).toList();
    final seen = <String>{};
    final merged = <SavedStockTemplate>[];

    // 数据库中用户已保存/修改过的标的优先（含最新收盘价与自定义买入理由）
    for (final t in dbTemplates) {
      final key = '${t.market.toUpperCase()}|${t.symbol.toUpperCase()}';
      if (seen.add(key)) merged.add(t);
    }
    // 追加内置常见股票/ETF 预设词库（清空演示数据后依然保留，无虚假持仓）
    for (final p in kDefaultStockTemplates) {
      final key = '${p.market.toUpperCase()}|${p.symbol.toUpperCase()}';
      if (seen.add(key)) merged.add(p);
    }
    return merged;
  }


  /// 更新指定标的的预计年股息率（基点 bps，0 表示无股息，450 表示 4.50%）
  Future<void> updateAssetDividendYield({
    required int assetId,
    required int dividendYieldBps,
  }) async {
    final db = await _appDb.database;
    final safeBps = dividendYieldBps < 0 ? 0 : dividendYieldBps;
    await db.update(
      'assets',
      {'dividend_yield_bps': safeBps},
      where: 'id = ?',
      whereArgs: [assetId],
    );
  }

  /// 修正标的类型（STOCK ↔ ETF）。仅允许在股票与 ETF 之间切换，不影响持仓与流水。
  Future<void> updateAssetType({
    required int assetId,
    required String assetType,
  }) async {
    final normalized = assetType.trim().toUpperCase();
    if (normalized != 'STOCK' && normalized != 'ETF') {
      throw ArgumentError('类型只能是 STOCK 或 ETF');
    }
    final db = await _appDb.database;
    final rows = await db.query(
      'assets',
      columns: ['id', 'asset_type', 'symbol', 'name'],
      where: 'id = ?',
      whereArgs: [assetId],
      limit: 1,
    );
    if (rows.isEmpty) throw StateError('标的不存在');
    final current = (rows.first['asset_type'] as String?) ?? '';
    if (current == 'CASH') {
      throw StateError('现金字典不可改为股票/ETF');
    }
    if (current == normalized) return;
    final n = await db.update(
      'assets',
      {'asset_type': normalized},
      where: "id = ? AND asset_type IN ('STOCK','ETF')",
      whereArgs: [assetId],
    );
    if (n == 0) throw StateError('无法更新该标的类型');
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
    String goalKind = 'CONSUMPTION',
    required int targetMinor,
    int savedMinor = 0,
    String currency = 'CNY',
  }) async {
    final db = await _appDb.database;
    return db.insert('goals', {
      'child_id': childId,
      'title': title.trim(),
      'goal_kind': goalKind,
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

  Future<ChildOverview> getOverview(int childId, {Map<String, int>? fxToCny, int? pointsRateMinor}) async {
    final db = await _appDb.database;
    final fxMap = fxToCny ?? await _fxToCnyMap();
    final currentYear = DateTime.now().year.toString();

    final childRows = await db.query('children', where: 'id = ?', whereArgs: [childId], limit: 1);
    final child = ChildProfile.fromMap(childRows.first);

    // 现金余额（按币种折算人民币）
    final cashRows = await db.rawQuery(
      "SELECT currency, COALESCE(SUM(amount_minor), 0) AS v FROM transactions WHERE child_id = ? AND approval_status = 'confirmed' GROUP BY currency",
      [childId],
    );
    var cashMinor = 0;
    for (final r in cashRows) {
      final cur = (r['currency'] as String?) ?? 'CNY';
      final raw = (r['v'] as num?)?.toInt() ?? 0;
      cashMinor += MoneyMath.convertMinorWithFx(minor: raw, rateScaled: fxMap[cur] ?? MoneyMath.fxScale);
    }

    // 累计分红（折算人民币）
    final divRows = await db.rawQuery(
      "SELECT currency, COALESCE(SUM(amount_minor), 0) AS v FROM transactions WHERE child_id = ? AND tx_type = 'DIVIDEND' AND approval_status = 'confirmed' GROUP BY currency",
      [childId],
    );
    var totalDividendMinor = 0;
    for (final r in divRows) {
      final cur = (r['currency'] as String?) ?? 'CNY';
      final raw = (r['v'] as num?)?.toInt() ?? 0;
      totalDividendMinor += MoneyMath.convertMinorWithFx(minor: raw, rateScaled: fxMap[cur] ?? MoneyMath.fxScale);
    }

    // 当年收到压岁钱与当年分红
    final yearRedRows = await db.rawQuery(
      "SELECT currency, COALESCE(SUM(amount_minor), 0) AS v FROM transactions WHERE child_id = ? AND tx_type = 'RED_ENVELOPE' AND approval_status = 'confirmed' AND substr(tx_date,1,4) = ? AND NOT EXISTS (SELECT 1 FROM transactions r WHERE r.reversal_of_tx_id = transactions.id AND r.approval_status = 'confirmed') GROUP BY currency",
      [childId, currentYear],
    );
    var yearRedEnvelopeMinor = 0;
    for (final r in yearRedRows) {
      final cur = (r['currency'] as String?) ?? 'CNY';
      yearRedEnvelopeMinor += MoneyMath.convertMinorWithFx(
        minor: (r['v'] as num?)?.toInt() ?? 0,
        rateScaled: fxMap[cur] ?? MoneyMath.fxScale,
      );
    }

    final yearDivRows = await db.rawQuery(
      "SELECT currency, COALESCE(SUM(amount_minor), 0) AS v FROM transactions WHERE child_id = ? AND tx_type = 'DIVIDEND' AND approval_status = 'confirmed' AND substr(tx_date,1,4) = ? GROUP BY currency",
      [childId, currentYear],
    );
    var yearDividendMinor = 0;
    for (final r in yearDivRows) {
      final cur = (r['currency'] as String?) ?? 'CNY';
      yearDividendMinor += MoneyMath.convertMinorWithFx(
        minor: (r['v'] as num?)?.toInt() ?? 0,
        rateScaled: fxMap[cur] ?? MoneyMath.fxScale,
      );
    }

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
             ast.thesis_note, ast.dividend_yield_bps,
             MIN(CASE WHEN td.trade_action = 'BUY' THEN t.tx_date ELSE NULL END) AS first_buy_date,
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
      final cur = (row['currency'] as String?) ?? 'CNY';
      final rate = fxMap[cur] ?? MoneyMath.fxScale;
      final mvCny = MoneyMath.convertMinorWithFx(minor: (row['mv_minor'] as num?)?.toInt() ?? 0, rateScaled: rate);
      final costCny = MoneyMath.convertMinorWithFx(minor: (row['cost_minor'] as num?)?.toInt() ?? 0, rateScaled: rate);
      final divCny = MoneyMath.convertMinorWithFx(minor: (row['dividend_minor'] as num?)?.toInt() ?? 0, rateScaled: rate);
      final type = row['asset_type'] as String;
      if (type == 'STOCK') stockMinor += mvCny;
      if (type == 'ETF') etfMinor += mvCny;
      totalGrowth += (mvCny - costCny);
      return HoldingSnapshot(
        assetId: row['asset_id'] as int,
        symbol: row['symbol'] as String,
        name: row['name'] as String,
        assetType: type,
        market: (row['market'] as String?) ?? 'CN_A',
        currency: cur,
        netQtyScaled: (row['net_qty_scaled'] as num?)?.toInt() ?? 0,
        costMinor: costCny,
        closePriceScaled: (row['close_price_scaled'] as num?)?.toInt() ?? 0,
        priceDate: row['price_date'] as String,
        marketValueMinor: mvCny,
        dividendMinor: divCny,
        thesisNote: row['thesis_note'] as String?,
        firstBuyDate: row['first_buy_date'] as String?,
        fxRateScaled: rate,
        dividendYieldBps: (row['dividend_yield_bps'] as num?)?.toInt() ?? 0,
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
    final liabRows = await db.query('liabilities', where: 'child_id = ?', whereArgs: [childId], orderBy: "CASE WHEN status = 'ACTIVE' THEN 0 ELSE 1 END, id DESC");
    final liabilities = liabRows.map(LiabilityItem.fromMap).toList();
    var liabilitiesMinor = 0;
    var paidOffCount = 0;
    for (final l in liabilities) {
      if (l.isPaidOff) {
        paidOffCount++;
      } else {
        liabilitiesMinor += MoneyMath.convertMinorWithFx(
          minor: l.remainingMinor,
          rateScaled: fxMap[l.currency] ?? MoneyMath.fxScale,
        );
      }
    }

    final resolvedPointsRate = pointsRateMinor ?? await getPointsRateMinor();
    final pointsBalance = await getChildPointsBalance(childId);
    final recentPoints = await listChildPoints(childId, limit: 10);

    return ChildOverview(
      child: child,
      cashMinor: cashMinor,
      stockMinor: stockMinor,
      etfMinor: etfMinor,
      liabilitiesMinor: liabilitiesMinor,
      totalDividendMinor: totalDividendMinor,
      totalGrowthMinor: totalGrowth,
      pendingCount: pendingCount,
      recentTransactions: recentRows.map(_mapTx).toList(),
      holdings: holdings,
      goals: goalRows.map(GoalItem.fromMap).toList(),
      liabilities: liabilities,
      paidOffLiabilitiesCount: paidOffCount,
      yearRedEnvelopeMinor: yearRedEnvelopeMinor,
      yearDividendMinor: yearDividendMinor,
      pointsBalance: pointsBalance,
      pointsRateMinor: resolvedPointsRate,
      recentPoints: recentPoints,
    );
  }

  Future<FamilyOverview> getAllChildrenOverview() async {
    final fxRates = await getLatestFxRates();
    final pointsRateMinor = await getPointsRateMinor();
    final fxMap = <String, int>{'CNY': MoneyMath.fxScale};
    for (final f in fxRates) {
      fxMap[f.baseCurrency] = f.rateScaled;
    }
    final children = await listChildren();
    final list = <ChildOverview>[];
    var totalAssets = 0;
    var totalLiabilities = 0;
    var totalPending = 0;
    for (final c in children) {
      final ov = await getOverview(c.id, fxToCny: fxMap, pointsRateMinor: pointsRateMinor);
      list.add(ov);
      totalAssets += ov.totalAssetsMinor;
      totalLiabilities += ov.liabilitiesMinor;
      totalPending += ov.pendingCount;
    }
    return FamilyOverview(
      childrenOverviews: list,
      totalFamilyAssetsMinor: totalAssets,
      totalFamilyLiabilitiesMinor: totalLiabilities,
      totalPendingCount: totalPending,
      fxRates: fxRates,
      pointsRateMinor: pointsRateMinor,
    );
  }


  static const String pointsRateSettingKey = 'points_rate_minor';

  /// 读取当前积分兑换比例（分/积分），默认 100 表示 1 积分 = ¥1.00
  Future<int> getPointsRateMinor() async {
    final db = await _appDb.database;
    final rows = await db.query(
      'app_settings',
      where: 'key = ?',
      whereArgs: [pointsRateSettingKey],
      limit: 1,
    );
    if (rows.isEmpty) return 100;
    final parsed = int.tryParse((rows.first['value'] ?? '').toString());
    return (parsed != null && parsed > 0) ? parsed : 100;
  }

  /// 更新积分兑换比例（整数分/积分，例如 50 表示 1 积分 = ¥0.50）
  Future<void> setPointsRateMinor(int rateMinor) async {
    if (rateMinor <= 0) {
      throw ArgumentError('兑换比例必须大于 0');
    }
    final db = await _appDb.database;
    await db.insert(
      'app_settings',
      {
        'key': pointsRateSettingKey,
        'value': rateMinor.toString(),
        'updated_at': DateTime.now().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<int> getChildPointsBalance(int childId) async {
    final db = await _appDb.database;
    final rows = await db.rawQuery(
      'SELECT COALESCE(SUM(points_delta), 0) AS v FROM points_ledger WHERE child_id = ?',
      [childId],
    );
    return (rows.first['v'] as num?)?.toInt() ?? 0;
  }

  Future<List<PointsLedgerItem>> listChildPoints(int childId, {int limit = 20}) async {
    final db = await _appDb.database;
    final rows = await db.query(
      'points_ledger',
      where: 'child_id = ?',
      whereArgs: [childId],
      orderBy: 'tx_date DESC, id DESC',
      limit: limit,
    );
    return rows.map(PointsLedgerItem.fromMap).toList();
  }

  /// 发放奖励积分（做家务/提前完成作业/取得好成绩/老师表扬/其他）
  Future<int> addRewardPoints({
    required int childId,
    required int points,
    required String category,
    String? note,
    String? txDate,
  }) async {
    if (points <= 0) {
      throw ArgumentError('奖励积分数必须大于 0');
    }
    const allowed = {'CHORE', 'HOMEWORK', 'GOOD_GRADE', 'TEACHER_PRAISE', 'OTHER'};
    final safeCategory = allowed.contains(category) ? category : 'OTHER';
    final db = await _appDb.database;
    return db.insert('points_ledger', {
      'child_id': childId,
      'points_delta': points,
      'category': safeCategory,
      'note': (note != null && note.trim().isNotEmpty) ? note.trim() : PointsLedgerItem.categoryLabelOf(safeCategory),
      'tx_date': txDate ?? _isoDate(DateTime.now()),
    });
  }


  /// 温和约定扣积分（最多扣至 0，防止孩子压力过大）
  Future<void> deductPenaltyPoints({
    required int childId,
    required int points,
    required String reasonTag,
    String? note,
    String? txDate,
  }) async {
    if (points <= 0) {
      throw ArgumentError('扣分数值必须为大于 0 的整数');
    }
    final db = await _appDb.database;
    final dateStr = txDate ?? _isoDate(DateTime.now());
    final cleanNote = (note != null && note.trim().isNotEmpty)
        ? '$reasonTag · ${note.trim()}'
        : reasonTag;

    await db.transaction((txn) async {
      final balRows = await txn.rawQuery(
        'SELECT COALESCE(SUM(points_delta), 0) AS v FROM points_ledger WHERE child_id = ?',
        [childId],
      );
      final balance = (balRows.first['v'] as num?)?.toInt() ?? 0;
      if (points > balance) {
        throw StateError('最多可扣 $balance 分（当前余额 $balance 积分，不会扣成负数）');
      }
      await txn.insert('points_ledger', {
        'child_id': childId,
        'points_delta': -points,
        'category': 'PENALTY',
        'note': cleanNote,
        'tx_date': dateStr,
      });
    });
  }

  /// 在单个事务内将奖励积分兑换成已确认现金流水（INTEREST 类型）并扣减积分
  Future<int> redeemPointsToCash({
    required int childId,
    required int points,
    required int accountId,
    String? note,
    String? txDate,
  }) async {
    if (points <= 0) {
      throw ArgumentError('兑换积分数必须大于 0');
    }
    final db = await _appDb.database;
    final dateStr = txDate ?? _isoDate(DateTime.now());
    final nowStr = DateTime.now().toIso8601String();

    return db.transaction((txn) async {
      final balRows = await txn.rawQuery(
        'SELECT COALESCE(SUM(points_delta), 0) AS v FROM points_ledger WHERE child_id = ?',
        [childId],
      );
      final balance = (balRows.first['v'] as num?)?.toInt() ?? 0;
      if (points > balance) {
        throw StateError('积分余额不足：当前可用 $balance 积分，想兑换 $points 积分');
      }

      final rateRows = await txn.query(
        'app_settings',
        where: 'key = ?',
        whereArgs: [pointsRateSettingKey],
        limit: 1,
      );
      final rateMinor = rateRows.isEmpty
          ? 100
          : (int.tryParse((rateRows.first['value'] ?? '').toString()) ?? 100);
      final safeRateMinor = rateMinor > 0 ? rateMinor : 100;
      final cashMinor = points * safeRateMinor;

      final cashAssetRows = await txn.query(
        'assets',
        columns: ['id'],
        where: "asset_type = 'CASH' AND symbol = 'CNY'",
        limit: 1,
      );
      final cnyAssetId = cashAssetRows.isEmpty ? null : cashAssetRows.first['id'] as int?;

      final txNote = (note != null && note.trim().isNotEmpty)
          ? '奖励积分兑换（$points 积分 × ${MoneyMath.formatMinor(safeRateMinor)}）· ${note.trim()}'
          : '奖励积分兑换（$points 积分 × ${MoneyMath.formatMinor(safeRateMinor)}）';

      final txId = await txn.insert('transactions', {
        'child_id': childId,
        'account_id': accountId,
        'asset_id': cnyAssetId,
        'tx_type': 'INTEREST',
        'amount_minor': cashMinor,
        'currency': 'CNY',
        'tx_date': dateStr,
        'approval_status': 'confirmed',
        'confirmed_by': '家长',
        'confirmed_at': nowStr,
        'sticker_or_note': txNote,
      });

      await txn.insert('points_ledger', {
        'child_id': childId,
        'points_delta': -points,
        'category': 'REDEEM',
        'note': txNote,
        'tx_date': dateStr,
        'redeemed_tx_id': txId,
      });

      return cashMinor;
    });
  }

  // ───────────── 礼物目录与兑换 ─────────────

  Future<List<GiftItem>> listGifts({bool activeOnly = true}) async {
    final db = await _appDb.database;
    final rows = await db.query(
      'gifts',
      where: activeOnly ? 'is_active = 1' : null,
      orderBy: 'sort_order ASC, id ASC',
    );
    return rows.map(GiftItem.fromMap).toList();
  }

  Future<int> addGift({
    required String name,
    String emoji = '🎁',
    String? description,
    int pointsCost = 0,
    int cashMinorCost = 0,
    int stock = -1,
    int sortOrder = 100,
  }) async {
    if (name.trim().isEmpty) throw ArgumentError('礼物名称不能为空');
    if (pointsCost <= 0 && cashMinorCost <= 0) {
      throw ArgumentError('积分价格与现金价格至少设置一项');
    }
    final db = await _appDb.database;
    return db.insert('gifts', {
      'name': name.trim(),
      'emoji': emoji.trim().isEmpty ? '🎁' : emoji.trim(),
      'description': (description != null && description.trim().isNotEmpty) ? description.trim() : null,
      'points_cost': pointsCost < 0 ? 0 : pointsCost,
      'cash_minor_cost': cashMinorCost < 0 ? 0 : cashMinorCost,
      'stock': stock,
      'is_active': 1,
      'sort_order': sortOrder,
    });
  }

  Future<void> updateGift({
    required int giftId,
    String? name,
    String? emoji,
    String? description,
    int? pointsCost,
    int? cashMinorCost,
    int? stock,
    bool? isActive,
    int? sortOrder,
  }) async {
    final db = await _appDb.database;
    final map = <String, Object?>{};
    if (name != null) map['name'] = name.trim();
    if (emoji != null) map['emoji'] = emoji.trim().isEmpty ? '🎁' : emoji.trim();
    if (description != null) {
      map['description'] = description.trim().isEmpty ? null : description.trim();
    }
    if (pointsCost != null) map['points_cost'] = pointsCost < 0 ? 0 : pointsCost;
    if (cashMinorCost != null) map['cash_minor_cost'] = cashMinorCost < 0 ? 0 : cashMinorCost;
    if (stock != null) map['stock'] = stock;
    if (isActive != null) map['is_active'] = isActive ? 1 : 0;
    if (sortOrder != null) map['sort_order'] = sortOrder;
    if (map.isEmpty) return;

    // 确保至少一种支付方式
    if (map.containsKey('points_cost') || map.containsKey('cash_minor_cost')) {
      final rows = await db.query('gifts', where: 'id = ?', whereArgs: [giftId], limit: 1);
      if (rows.isEmpty) throw StateError('礼物不存在');
      final cur = rows.first;
      final p = (map['points_cost'] as int?) ?? ((cur['points_cost'] as num?)?.toInt() ?? 0);
      final c = (map['cash_minor_cost'] as int?) ?? ((cur['cash_minor_cost'] as num?)?.toInt() ?? 0);
      if (p <= 0 && c <= 0) {
        throw ArgumentError('积分价格与现金价格至少保留一项');
      }
    }

    await db.update('gifts', map, where: 'id = ?', whereArgs: [giftId]);
  }

  Future<List<GiftRedemptionItem>> listGiftRedemptions({
    int? childId,
    int limit = 50,
  }) async {
    final db = await _appDb.database;
    final where = childId != null ? 'r.child_id = ?' : null;
    final args = childId != null ? [childId] : null;
    final rows = await db.rawQuery('''
      SELECT r.*, g.name AS gift_name, g.emoji AS gift_emoji
      FROM gift_redemptions r
      JOIN gifts g ON g.id = r.gift_id
      ${where != null ? 'WHERE $where' : ''}
      ORDER BY r.redeemed_at DESC, r.id DESC
      LIMIT ?
    ''', [...?args, limit]);
    return rows.map(GiftRedemptionItem.fromMap).toList();
  }

  /// 兑换礼物（方案 B：固定组合）。
  /// points_cost > 0 则扣积分；cash_minor_cost > 0 则从现金口袋记已确认 EXPENSE；两者可同时扣。
  Future<int> redeemGift({
    required int childId,
    required int giftId,
    int? accountId,
    String? note,
  }) async {
    final db = await _appDb.database;
    final now = DateTime.now();
    final dateStr = _isoDate(now);
    final nowStr = now.toIso8601String();

    return db.transaction((txn) async {
      final giftRows = await txn.query('gifts', where: 'id = ?', whereArgs: [giftId], limit: 1);
      if (giftRows.isEmpty) throw StateError('礼物不存在');
      final gift = GiftItem.fromMap(giftRows.first);
      if (!gift.isActive) throw StateError('该礼物已下架');
      if (!gift.inStock) throw StateError('该礼物库存不足');
      if (!gift.hasPointsOption && !gift.hasCashOption) {
        throw StateError('该礼物未配置有效价格');
      }

      int pointsUsed = 0;
      int cashUsed = 0;
      int? usedAccountId;
      int? txId;
      int? pointsLedgerId;

      // 1) 扣积分（若需要）
      if (gift.hasPointsOption) {
        pointsUsed = gift.pointsCost;
        final balRows = await txn.rawQuery(
          'SELECT COALESCE(SUM(points_delta), 0) AS v FROM points_ledger WHERE child_id = ?',
          [childId],
        );
        final balance = (balRows.first['v'] as num?)?.toInt() ?? 0;
        if (pointsUsed > balance) {
          throw StateError('积分不足：当前 $balance 积分，需要 $pointsUsed 积分');
        }
        pointsLedgerId = await txn.insert('points_ledger', {
          'child_id': childId,
          'points_delta': -pointsUsed,
          'category': 'REDEEM',
          'note': '兑换礼物：${gift.emoji} ${gift.name}',
          'tx_date': dateStr,
        });
      }

      // 2) 扣现金（若需要）
      if (gift.hasCashOption) {
        cashUsed = gift.cashMinorCost;

        if (accountId != null) {
          usedAccountId = accountId;
        } else {
          final accRows = await txn.query(
            'accounts',
            columns: ['id'],
            where: "child_id = ? AND account_type = 'CASH_POCKET' AND is_archived = 0",
            whereArgs: [childId],
            limit: 1,
          );
          if (accRows.isEmpty) throw StateError('未找到现金口袋账户');
          usedAccountId = accRows.first['id'] as int;
        }

        final cashRows = await txn.rawQuery(
          '''SELECT COALESCE(SUM(amount_minor), 0) AS v FROM transactions
             WHERE child_id = ? AND approval_status = 'confirmed' AND currency = 'CNY' ''',
          [childId],
        );
        final cashBal = (cashRows.first['v'] as num?)?.toInt() ?? 0;
        if (cashUsed > cashBal) {
          throw StateError(
            '现金不足：当前约 ${MoneyMath.formatMinor(cashBal)}，需要 ${MoneyMath.formatMinor(cashUsed)}',
          );
        }

        final cashAssetRows = await txn.query(
          'assets',
          columns: ['id'],
          where: "asset_type = 'CASH' AND symbol = 'CNY'",
          limit: 1,
        );
        final cnyAssetId = cashAssetRows.isEmpty ? null : cashAssetRows.first['id'] as int?;

        final txNote = (note != null && note.trim().isNotEmpty)
            ? '兑换礼物：${gift.emoji} ${gift.name} · ${note.trim()}'
            : '兑换礼物：${gift.emoji} ${gift.name}';

        txId = await txn.insert('transactions', {
          'child_id': childId,
          'account_id': usedAccountId,
          'asset_id': cnyAssetId,
          'tx_type': 'EXPENSE',
          'amount_minor': -cashUsed,
          'currency': 'CNY',
          'tx_date': dateStr,
          'approval_status': 'confirmed',
          'confirmed_by': '礼物兑换',
          'confirmed_at': nowStr,
          'sticker_or_note': txNote,
        });
      }

      // 3) 扣库存
      if (!gift.isUnlimited) {
        final updated = await txn.rawUpdate(
          'UPDATE gifts SET stock = stock - 1 WHERE id = ? AND stock > 0',
          [giftId],
        );
        if (updated == 0) throw StateError('该礼物库存不足');
      }

      // 4) 兑换记录
      final redemptionId = await txn.insert('gift_redemptions', {
        'child_id': childId,
        'gift_id': giftId,
        'points_used': pointsUsed,
        'cash_minor_used': cashUsed,
        'account_id': usedAccountId,
        'tx_id': txId,
        'points_ledger_id': pointsLedgerId,
        'note': note,
        'redeemed_at': nowStr,
      });

      return redemptionId;
    });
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
