import 'package:decimal/decimal.dart';
import 'package:dio/dio.dart';
import 'package:oewang/core/result/app_error.dart';
import 'package:oewang/core/result/result.dart';
import 'package:oewang/data/repositories/rates_repository.dart';
import 'package:oewang/data/repositories_remote/dio_error_mapper.dart';
import 'package:oewang/data/services/api/api_client.dart';

class RatesRepositoryRemote implements RatesRepository {
  RatesRepositoryRemote(this._api);
  final ApiClient _api;

  /// `GET /v1/fx/currencies`: the `/v1/fx/rates` rows, unpaged. The rates
  /// list caps a page at 100 and the snapshot holds about 170 currencies.
  @override
  Future<Result<Map<String, Decimal>, AppError>> rates() async {
    try {
      final data = envelopeData(await _api.get('/fx/currencies'));
      return Success({
        for (final r in (data as List?) ?? const [])
          (r as Map)['currency_code'] as String: Decimal.parse(
            r['rate'] as String,
          ),
      });
    } on DioException catch (e) {
      return Failure(mapDioError(e));
    } on Exception {
      return const Failure(UnknownError());
    }
  }
}
