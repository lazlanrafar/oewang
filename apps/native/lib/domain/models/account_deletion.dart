/// A workspace the user owns that others still use: deleting the account
/// needs a decision for it (delete it, or hand it to one of [members]).
class SharedWorkspace {
  const SharedWorkspace({
    required this.id,
    required this.name,
    required this.members,
  });

  final String id;
  final String name;

  /// Its other active members; the user is not among them.
  final List<DeletionMember> members;
}

class DeletionMember {
  const DeletionMember({
    required this.userId,
    required this.name,
    required this.email,
    required this.role,
  });

  final String userId;
  final String name;
  final String email;
  final String role;
}

/// What happens to one shared workspace: deleted when [toUserId] is null,
/// else handed to that member.
class WorkspaceDecision {
  const WorkspaceDecision.delete(this.workspaceId) : toUserId = null;
  const WorkspaceDecision.transfer(this.workspaceId, String this.toUserId);

  final String workspaceId;
  final String? toUserId;
}
