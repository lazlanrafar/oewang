import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oewang/data/repositories_fake/rates_repository_fake.dart';

void main() {
  group('RatesRepositoryFake', () {
    test('default seed contains IDR / SGD / USD against IDR', () async {
      final res = await RatesRepositoryFake().rates();
      final map = res.fold((ok) => ok, (_) => const <String, Decimal>{});
      expect(map['IDR'], Decimal.one);
      expect(map['SGD']!.round(), Decimal.fromInt(13320));
      expect(map.containsKey('USD'), isTrue);
    });
  });
}
