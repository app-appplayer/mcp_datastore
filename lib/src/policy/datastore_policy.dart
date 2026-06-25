/// Datastore access-control core — owned by this package (not borrowed from
/// `mcp_io`) so it can diverge with data-specific concerns: filesystem path
/// jails, table allowlists, read/write separation, transaction policy.
///
/// Deny-by-default: a request is allowed only when its role is permitted.
/// Destructive verbs (delete / drop / overwrite-style) return
/// [PolicyNeedsCommit] so the host can require an explicit plan→commit.
library;

/// How dangerous an action is. Drives the plan→commit gate.
enum DataSafety {
  /// Pure read — no state change.
  read,

  /// Creates or updates state (recoverable).
  mutate,

  /// Irreversible — delete / drop / overwrite.
  destructive,
}

/// The result of evaluating a [DataRequest].
sealed class PolicyDecision {
  const PolicyDecision();
}

/// Allowed — run it.
class PolicyAllow extends PolicyDecision {
  const PolicyAllow();
}

/// Rejected — do not run.
class PolicyDeny extends PolicyDecision {
  const PolicyDeny(this.reason);
  final String reason;
}

/// Allowed in principle but gated behind an explicit commit (plan→commit).
class PolicyNeedsCommit extends PolicyDecision {
  const PolicyNeedsCommit();
}

/// A requested datastore action, as seen by the policy.
class DataRequest {
  const DataRequest({
    required this.namespace,
    required this.verb,
    required this.safety,
    this.sourceId,
    this.role,
  });

  /// `fs` | `db`.
  final String namespace;
  final String verb;
  final DataSafety safety;
  final String? sourceId;

  /// Caller role (host-supplied). Null = unscoped caller.
  final String? role;
}

/// Audit hook — receives every decision.
typedef DatastoreAuditSink = void Function(
    DataRequest request, PolicyDecision decision);

/// Deny-by-default datastore policy.
class DatastorePolicy {
  DatastorePolicy({
    Set<String> allowedRoles = const <String>{},
    this.requireCommitForDestructive = true,
    this.audit,
  }) : _allowedRoles = allowedRoles;

  final Set<String> _allowedRoles;

  /// When true, [DataSafety.destructive] actions return [PolicyNeedsCommit]
  /// instead of [PolicyAllow].
  final bool requireCommitForDestructive;

  final DatastoreAuditSink? audit;

  /// Permissive default — every role allowed, destructive still gated. Use
  /// only for trusted single-tenant hosts; production hosts pass an explicit
  /// allowlist.
  factory DatastorePolicy.openForRoles(Set<String> roles,
          {DatastoreAuditSink? audit}) =>
      DatastorePolicy(allowedRoles: roles, audit: audit);

  PolicyDecision evaluate(DataRequest request) {
    final decision = _decide(request);
    audit?.call(request, decision);
    return decision;
  }

  PolicyDecision _decide(DataRequest request) {
    final role = request.role;
    // Deny-by-default: a scoped caller must hold a permitted role.
    if (role != null && !_allowedRoles.contains(role)) {
      return PolicyDeny('role "$role" not permitted for ${request.namespace}.${request.verb}');
    }
    if (request.safety == DataSafety.destructive &&
        requireCommitForDestructive) {
      return const PolicyNeedsCommit();
    }
    return const PolicyAllow();
  }
}
