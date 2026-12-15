import 'package:decimal/decimal.dart';
import 'package:oewang/core/result/app_error.dart';
import 'package:oewang/core/result/result.dart';

abstract class RatesRepository {
  /// Every currency of the newest daily snapshot, code to its rate against
  /// the workspace currency: `1 code = N workspace currency` (FX-2). A
  /// suggestion only; the rate the person confirms is what is stored (D39).
  Future<Result<Map<String, Decimal>, AppError>> rates();
}
