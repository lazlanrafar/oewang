import 'package:oewang/domain/models/account_deletion.dart';

/// `GET /v1/auth/me/deletion` → `{ workspaces: [{ id, name, members }] }`.
List<SharedWorkspace> sharedWorkspacesFromJson(Map<String, dynamic> json) => [
  for (final w in (json['workspaces'] as List?) ?? const [])
    SharedWorkspace(
      id: (w as Map<String, dynamic>)['id'] as String,
      name: w['name'] as String? ?? '',
      members: [
        for (final m in (w['members'] as List?) ?? const [])
          DeletionMember(
            userId: (m as Map<String, dynamic>)['user_id'] as String,
            name: m['name'] as String? ?? '',
            email: m['email'] as String? ?? '',
            role: m['role'] as String? ?? 'member',
          ),
      ],
    ),
];

/// The `workspaces` entry of `POST /v1/auth/me/delete`.
Map<String, dynamic> decisionToJson(WorkspaceDecision d) => {
  'id': d.workspaceId,
  if (d.toUserId == null)
    'action': 'delete'
  else ...{
    'action': 'transfer',
    'to_user_id': d.toUserId,
  },
};
