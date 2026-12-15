import 'package:flutter_test/flutter_test.dart';
import 'package:oewang/components/organisms/auth/auth_passkey_view_model.dart';
import 'package:oewang/data/repositories_remote/passkeys_repository_remote.dart';
import 'package:oewang/data/services/passkeys/passkey_authenticator.dart';
import 'package:oewang/data/services/storage/secure_storage_service.dart';

import '../support/fake_owe1_api.dart';

class _Device extends DevicePasskeys {
  @override
  Future<Map<String, dynamic>> create(Map<String, dynamic> options) async => {
    'id': 'cred-${options['n']}',
  };
}

/// D142: adding a passkey carries the current password, and a refused one
/// uses up the ceremony, so a retry starts a new one.
void main() {
  test(
    'a refused password shows its error and the retry starts over',
    () async {
      var starts = 0;
      final server = FakeOwe1Api((api, req) async {
        if (req.path.endsWith('/register/start')) {
          starts++;
          return api.envelope(req, {
            'ceremony_id': 'c$starts',
            'options': {'n': starts},
          });
        }
        final body = req.body! as Map<String, dynamic>;
        if (body['current_password'] != 'right') {
          return api.envelope(
            req,
            null,
            status: 422,
            code: 'VALIDATION_FAILED',
            fields: {'current_password': 'That password is not right.'},
          );
        }
        return api.envelope(req, {'id': 'pk1'}, status: 201);
      });
      final vm = PasskeyViewModel(
        passkeys: PasskeysRepositoryRemote(
          api: server.client(),
          storage: SecureStorageService(),
        ),
        device: _Device(),
      );

      expect(await vm.add('wrong'), false);
      expect(vm.error, 'That password is not right.');

      expect(await vm.add('right'), true);
      expect(vm.error, isNull);

      expect(server.requests.map((r) => r.toString()), [
        'POST /v1/auth/passkeys/register/start',
        'POST /v1/auth/passkeys/register/finish',
        'POST /v1/auth/passkeys/register/start',
        'POST /v1/auth/passkeys/register/finish',
      ]);
      expect(server.requests.last.body, {
        'ceremony_id': 'c2',
        'name': null,
        'credential': {'id': 'cred-2'},
        'current_password': 'right',
      });
    },
  );
}
