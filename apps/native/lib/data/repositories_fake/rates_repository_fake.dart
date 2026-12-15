import 'package:decimal/decimal.dart';
import 'package:oewang/core/result/app_error.dart';
import 'package:oewang/core/result/result.dart';
import 'package:oewang/data/repositories/rates_repository.dart';

class RatesRepositoryFake implements RatesRepository {
  RatesRepositoryFake({Map<String, Decimal>? seed})
    : _seed = seed ?? _defaultSeed;

  /// A workspace in IDR: `1 code = N IDR`. Numbers match the IMG_2260
  /// screenshot.
  static final _defaultSeed = <String, Decimal>{
    'IDR': Decimal.one,
    'SGD': Decimal.parse('13319.6486421'),
    'USD': Decimal.parse('16834.504124'),
  };

  final Map<String, Decimal> _seed;

  @override
  Future<Result<Map<String, Decimal>, AppError>> rates() async {
    await Future<void>.delayed(const Duration(milliseconds: 10));
    return Success(Map<String, Decimal>.unmodifiable(_seed));
  }
}
