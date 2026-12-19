import 'package:flutter_test/flutter_test.dart';
import 'package:kids_red_envelope_app/models/ledger_models.dart';

void main() {
  group('MoneyMath V2 整数精度测试', () {
    test('元字符串安全转整数分', () {
      expect(MoneyMath.parseMajorToMinor('200'), 20000);
      expect(MoneyMath.parseMajorToMinor('45.50'), 4550);
      expect(MoneyMath.parseMajorToMinor('¥1,234.5'), 123450);
      expect(MoneyMath.parseMajorToMinor('abc'), isNull);
    });

    test('成交本金缩放换算为分', () {
      final minor = MoneyMath.tradePrincipalMinor(
        qtyScaled: 500000000,
        priceScaled: 38000,
      );
      expect(minor, 190000);
    });

    test('孩子 18 岁交接倒计时计算', () {
      const c = ChildProfile(
        id: 1,
        name: '乐乐',
        avatarKey: 'bear',
        themeColor: '#FF8A4C',
        birthDate: '2018-06-01',
        handoverDate: '2036-06-01',
        defaultCurrency: 'CNY',
      );
      expect(c.daysUntilHandover(DateTime(2036, 5, 22)), 10);
    });
  });
}
