part of 'fake_backend.dart';

/// Simulated result of the post-commit Gmail SMTP attempt for API-07 (EXT-03).
enum InviteEmailOutcome {
  /// SMTP accepted the message and the confirmation was persisted.
  sent,

  /// SMTP, TLS or credential failure; the invite stays valid.
  failed,

  /// The 10 second SMTP timeout elapsed; the outcome is unconfirmed.
  timedOut,

  /// SMTP accepted the message but the confirmation was never persisted, so
  /// the first response says `emailSent: true` while every replay says false.
  sentButUnrecorded,
}

/// One post-commit email attempt recorded by [FakeInviteEmailDispatcher].
typedef InviteEmailAttempt = ({
  String orgId,
  String inviteId,
  String inviteCode,
  String recipient,
});

/// Stand-in for the Email Dispatcher: counts attempts and simulates outcomes.
final class FakeInviteEmailDispatcher {
  /// Outcome applied to the next attempt.
  InviteEmailOutcome outcome = InviteEmailOutcome.sent;

  final _attempts = <InviteEmailAttempt>[];

  /// Every email attempt, successful or not, in order.
  List<InviteEmailAttempt> get attempts => List.unmodifiable(_attempts);
}

/// A live change to a user's Organization membership, mirrored onto their
/// `UserAccount` by the real backend (API-04, API-09, API-10, API-06).
typedef MembershipChange = ({
  String uid,
  String? orgId,
  bool isAdmin,
  List<String> assignedQueueIds,
});

const _inviteLifetime = Duration(days: 7);
const _idempotencyLifetime = Duration(hours: 24);
const _emailWindow = Duration(hours: 24);
const _reauthWindow = Duration(seconds: 300);
const _maxStaff = 10;
const _maxActiveQueues = 5;
const _maxQueuesPerStaff = 5;
const _maxDailyInviteEmails = 10;
const _redeemAttemptLimit = 5;

/// Staff invite codes allow L (API.md, DB-05, DB-06).
const _inviteCodeAlphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

/// Queue fallback codes exclude 0, O, 1, I and L (R-06, API.md).
const _queueCodeAlphabet = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';

final _resourceId = RegExp(r'^[^\s/]{1,128}$');
final _emailAddress = RegExp(r'^[^\s@\r\n]+@[^\s@\r\n]+\.[^\s@\r\n]+$');
final _inviteCodeFormat = RegExp('^[$_inviteCodeAlphabet]{8}\$');
final _prefixFormat = RegExp(r'^[A-Z]{1,3}$');
final _controlCharacter = RegExp(r'[\u0000-\u001f\u007f]');

final class _StaffRecord {
  _StaffRecord({
    required this.uid,
    required this.displayName,
    required this.orgId,
    required this.assignedQueueIds,
    required this.joinedAt,
  });

  final String uid;
  final String displayName;
  final String orgId;
  List<String> assignedQueueIds;
  final DateTime joinedAt;
}

/// DB-15: the persisted response of one idempotent command.
final class _Idempotent {
  _Idempotent({
    required this.operation,
    required this.scope,
    required this.expiresAt,
    required this.snapshot,
  });

  final String operation;
  final String scope;
  final DateTime expiresAt;
  Object snapshot;
}

/// Organization, Team and invite state layered on the shared fake backend.
final class _Directory {
  final staff = <String, _StaffRecord>{};
  final invites = <String, StaffInvite>{};
  final idempotency = <(String, String), _Idempotent>{};
  final emailWindows = <String, ({DateTime start, int count})>{};
  final redeemWindows = <String, ({DateTime expiresAt, int count})>{};
  final deletedOrganizations = <String>{};
  final emailDispatcher = FakeInviteEmailDispatcher();
  final orgChanges = StreamController<String>.broadcast();
  final membershipChanges = StreamController<MembershipChange>.broadcast();
  final random = Random(20261220);
  int nextOrganization = 0;
  int nextQueue = 0;
  int nextInvite = 0;

  Future<void> close() =>
      Future.wait([orgChanges.close(), membershipChanges.close()]);
}

/// Organization, Queue configuration and Team commands (API-04 to API-14) and
/// their live reads (API-25, API-26) over the shared fake state.
///
/// Every method takes the authenticated [CallerIdentity] and checks role and
/// live Organization membership on each call, as the Command API does (AD-05).
extension FakeBackendOrganization on FakeBackend {
  /// The simulated invite email gateway (EXT-03).
  FakeInviteEmailDispatcher get inviteEmail => _directory.emailDispatcher;

  /// Membership changes the real backend mirrors onto `UserAccount` (API-22).
  Stream<MembershipChange> watchMembershipChanges() =>
      _directory.membershipChanges.stream;

  /// Adopts the membership recorded on a signed-in fake account.
  ///
  /// The in-memory Auth fake owns `UserAccount`, so a session may arrive with
  /// a membership this backend never granted. A live record always wins; only
  /// accounts the backend does not know are adopted. An adopted Admin replaces
  /// the seeded placeholder Admin. Unknown Organizations are ignored.
  void registerMembership({
    required String uid,
    required String displayName,
    required String orgId,
    required bool isAdmin,
    List<String> assignedQueueIds = const [],
  }) {
    if (_membershipOrg(uid) != null) return;
    final organization = _organizations[orgId];
    if (organization == null ||
        _directory.deletedOrganizations.contains(orgId)) {
      return;
    }
    if (isAdmin) {
      _organizations[orgId] = Organization(
        orgId: orgId,
        nameAr: organization.nameAr,
        nameEn: organization.nameEn,
        category: organization.category,
        adminUid: uid,
        activeQueueCount: organization.activeQueueCount,
        staffCount: organization.staffCount,
        createdAt: organization.createdAt,
        updatedAt: organization.updatedAt,
      );
    } else {
      _directory.staff[uid] = _StaffRecord(
        uid: uid,
        displayName: displayName,
        orgId: orgId,
        assignedQueueIds: [
          for (final queueId in assignedQueueIds)
            if (_queues[queueId] case final queue?
                when queue.config.orgId == orgId && !queue.config.archived)
              queueId,
        ],
        joinedAt: _now,
      );
    }
    _directory.orgChanges.add(orgId);
  }

  /// API-04 `createOrganization`.
  Organization createOrganization(
    CallerIdentity caller, {
    required String requestId,
    String? nameAr,
    String? nameEn,
    required OrganizationCategory category,
  }) {
    _requireProvider(caller);
    final id = _requestId(requestId);
    final arabic = _optionalName(nameAr, 'nameAr', 80);
    final english = _optionalName(nameEn, 'nameEn', 80);
    if (arabic == null && english == null) throw _invalid('nameAr');
    if (!caller.emailVerified) {
      throw const ApiFailure(errorCode: 'email_not_verified');
    }
    final replay = _replayed<Organization>(
      caller,
      id,
      'createOrganization',
      'organization',
    );
    if (replay != null) return replay;
    if (_membershipOrg(caller.uid) != null) {
      throw const ApiFailure(errorCode: 'already_in_organization');
    }
    final now = _now;
    final orgId =
        'org_${(++_directory.nextOrganization).toString().padLeft(10, '0')}';
    _organizations[orgId] = Organization(
      orgId: orgId,
      nameAr: arabic,
      nameEn: english,
      category: category,
      adminUid: caller.uid,
      activeQueueCount: 0,
      staffCount: 0,
      createdAt: now,
      updatedAt: now,
    );
    final created = _organizationView(orgId);
    _remember(caller, id, 'createOrganization', 'organization', created);
    _announceMembership(caller.uid, orgId: orgId, isAdmin: true);
    _directory.orgChanges.add(orgId);
    return created;
  }

  /// API-05 `updateOrganization`.
  Organization updateOrganization(
    CallerIdentity caller, {
    required String orgId,
    FieldPatch<String?> nameAr = const FieldPatch.keep(),
    FieldPatch<String?> nameEn = const FieldPatch.keep(),
    OrganizationCategory? category,
  }) {
    _requireProvider(caller);
    final target = _resource(orgId, 'orgId');
    final nextAr = switch (nameAr) {
      FieldSet(:final value) => _optionalName(value, 'nameAr', 80),
      FieldKept() => null,
    };
    final nextEn = switch (nameEn) {
      FieldSet(:final value) => _optionalName(value, 'nameEn', 80),
      FieldKept() => null,
    };
    final organization = _requireAdminOrg(caller, target);
    final arabic = nameAr is FieldSet<String?> ? nextAr : organization.nameAr;
    final english = nameEn is FieldSet<String?> ? nextEn : organization.nameEn;
    if (arabic == null && english == null) {
      throw _invalid(
        nameAr is FieldSet<String?> && nextAr == null ? 'nameAr' : 'nameEn',
      );
    }
    _organizations[target] = Organization(
      orgId: target,
      nameAr: arabic,
      nameEn: english,
      category: category ?? organization.category,
      adminUid: organization.adminUid,
      activeQueueCount: organization.activeQueueCount,
      staffCount: organization.staffCount,
      createdAt: organization.createdAt,
      updatedAt: _now,
    );
    // The Organization names are mirrored onto every Queue projection.
    for (final queue in _orgQueues(target)) {
      if (!queue.config.archived) _publishProjection(queue);
    }
    _directory.orgChanges.add(target);
    return _organizationView(target);
  }

  /// API-06 `deleteOrganization`.
  DeleteOrganizationResult deleteOrganization(
    CallerIdentity caller, {
    required String orgId,
    required String confirmPhrase,
  }) {
    _requireProvider(caller);
    final target = _resource(orgId, 'orgId');
    if (confirmPhrase.trim() != 'DELETE') throw _invalid('confirmPhrase');
    if (_now.difference(caller.lastAuthAt) > _reauthWindow) {
      throw const ApiFailure(errorCode: 'reauth_required');
    }
    final organization = _requireAdminOrg(caller, target);
    final queues = _orgQueues(target).toList();
    for (final queue in queues) {
      if (!queue.config.archived && _hasActiveState(queue)) {
        throw const ApiFailure(errorCode: 'queues_not_closed');
      }
    }
    final removed = _orgStaff(target).toList();
    for (final member in removed) {
      _directory.staff.remove(member.uid);
    }
    for (final invite in _pendingInvites(target)) {
      _directory.invites[invite.inviteId] = invite.withStatus(
        StaffInviteStatus.revoked,
      );
    }
    var archivedCount = 0;
    for (final queue in queues) {
      if (queue.config.archived) continue;
      archivedCount++;
      queue.config = _configWith(queue.config, archived: true);
      queue.updatedAt = _now;
    }
    _directory.deletedOrganizations.add(target);
    for (final member in removed) {
      _announceMembership(member.uid, orgId: null);
    }
    _announceMembership(organization.adminUid, orgId: null);
    _directory.orgChanges.add(target);
    return DeleteOrganizationResult(
      removedStaffCount: removed.length,
      archivedQueueCount: archivedCount,
    );
  }

  /// API-07 `createStaffInvite`.
  CreateStaffInviteResult createStaffInvite(
    CallerIdentity caller, {
    required String requestId,
    required String orgId,
    required List<String> assignedQueueIds,
    String? email,
  }) {
    _requireProvider(caller);
    final id = _requestId(requestId);
    final target = _resource(orgId, 'orgId');
    final queueIds = _resourceList(
      assignedQueueIds,
      'assignedQueueIds',
      min: 1,
      max: _maxQueuesPerStaff,
    );
    final recipient = _optionalEmail(email);
    _requireAdminOrg(caller, target);
    final replay = _replayed<CreateStaffInviteResult>(
      caller,
      id,
      'createStaffInvite',
      target,
    );
    if (replay != null) return replay;
    _requireActiveQueues(target, queueIds);
    if (_orgStaff(target).length + _pendingInvites(target).length >=
        _maxStaff) {
      throw const ApiFailure(errorCode: 'staff_cap_reached');
    }
    final now = _now;
    final code = _newInviteCode();
    final inviteId =
        'inv_${(++_directory.nextInvite).toString().padLeft(10, '0')}';
    final invite = StaffInvite(
      inviteId: inviteId,
      orgId: target,
      inviteCode: code,
      email: recipient,
      assignedQueueIds: queueIds,
      status: StaffInviteStatus.pending,
      expiresAt: now.add(_inviteLifetime),
      createdAt: now,
    );
    _directory.invites[inviteId] = invite;

    var deliveryPending = false;
    if (recipient != null) {
      var window = _directory.emailWindows[target];
      if (window == null || !window.start.add(_emailWindow).isAfter(now)) {
        window = (start: now, count: 0);
      }
      if (window.count < _maxDailyInviteEmails) {
        _directory.emailWindows[target] = (
          start: window.start,
          count: window.count + 1,
        );
        deliveryPending = true;
      } else {
        _directory.emailWindows[target] = window;
      }
    }
    final persisted = CreateStaffInviteResult(invite: invite, emailSent: false);
    _remember(caller, id, 'createStaffInvite', target, persisted);
    _directory.orgChanges.add(target);
    if (!deliveryPending) return persisted;

    // Post-commit: the single winning invocation calls the email gateway once.
    final dispatcher = _directory.emailDispatcher;
    dispatcher._attempts.add((
      orgId: target,
      inviteId: inviteId,
      inviteCode: code,
      recipient: recipient!,
    ));
    switch (dispatcher.outcome) {
      case InviteEmailOutcome.sent:
        final confirmed = CreateStaffInviteResult(
          invite: invite,
          emailSent: true,
        );
        _directory.idempotency[(caller.uid, id)]!.snapshot = confirmed;
        return confirmed;
      case InviteEmailOutcome.sentButUnrecorded:
        return CreateStaffInviteResult(invite: invite, emailSent: true);
      case InviteEmailOutcome.failed || InviteEmailOutcome.timedOut:
        return persisted;
    }
  }

  /// API-08 `revokeStaffInvite`.
  void revokeStaffInvite(
    CallerIdentity caller, {
    required String orgId,
    required String inviteId,
  }) {
    _requireProvider(caller);
    final target = _resource(orgId, 'orgId');
    final id = _resource(inviteId, 'inviteId');
    _requireAdminOrg(caller, target);
    final invite = _directory.invites[id];
    if (invite == null || invite.orgId != target) {
      throw const ApiFailure(errorCode: 'invite_invalid_or_expired');
    }
    if (invite.status == StaffInviteStatus.revoked) return;
    if (!_isPending(invite)) {
      throw const ApiFailure(errorCode: 'invite_invalid_or_expired');
    }
    _directory.invites[id] = invite.withStatus(StaffInviteStatus.revoked);
    _directory.orgChanges.add(target);
  }

  /// API-09 `redeemStaffInvite`.
  RedeemStaffInviteResult redeemStaffInvite(
    CallerIdentity caller,
    String inviteCode,
  ) {
    if (caller.role == CallerRole.customer) {
      throw const ApiFailure(errorCode: 'customer_cannot_redeem_invite');
    }
    if (!caller.emailVerified) {
      throw const ApiFailure(errorCode: 'email_not_verified');
    }
    final code = inviteCode.trim().toUpperCase();
    if (!_inviteCodeFormat.hasMatch(code)) throw _invalid('inviteCode');
    _consumeRedeemAttempt(caller.uid);
    if (_membershipOrg(caller.uid) != null) {
      throw const ApiFailure(errorCode: 'already_in_organization');
    }
    final invite = _directory.invites.values
        .where((candidate) => candidate.inviteCode == code)
        .firstOrNull;
    if (invite == null ||
        !_isPending(invite) ||
        _organizations[invite.orgId] == null ||
        _directory.deletedOrganizations.contains(invite.orgId)) {
      throw const ApiFailure(errorCode: 'invite_invalid_or_expired');
    }
    final organization = _organizationView(invite.orgId);
    final otherPending = _pendingInvites(invite.orgId)
        .where((other) => other.inviteId != invite.inviteId)
        .length;
    if (organization.staffCount >= _maxStaff ||
        organization.staffCount + 1 + otherPending > _maxStaff) {
      throw const ApiFailure(errorCode: 'staff_cap_reached');
    }
    final assigned = [
      for (final queueId in invite.assignedQueueIds)
        if (_queues[queueId] case final queue?
            when queue.config.orgId == invite.orgId && !queue.config.archived)
          queueId,
    ];
    _directory.invites[invite.inviteId] = invite.withStatus(
      StaffInviteStatus.redeemed,
    );
    _directory.staff[caller.uid] = _StaffRecord(
      uid: caller.uid,
      displayName: caller.displayName,
      orgId: invite.orgId,
      assignedQueueIds: assigned,
      joinedAt: _now,
    );
    _announceMembership(
      caller.uid,
      orgId: invite.orgId,
      assignedQueueIds: assigned,
    );
    _directory.orgChanges.add(invite.orgId);
    return RedeemStaffInviteResult(
      organization: _organizationView(invite.orgId),
      assignedQueueIds: assigned,
    );
  }

  /// API-10 `manageStaffMember` with `action: "assignQueues"`.
  StaffMember assignStaffQueues(
    CallerIdentity caller, {
    required String orgId,
    required String staffUid,
    required List<String> assignedQueueIds,
  }) {
    _requireProvider(caller);
    final target = _resource(orgId, 'orgId');
    final uid = _resource(staffUid, 'staffUid');
    if (uid == caller.uid) throw _invalid('staffUid');
    final queueIds = _resourceList(
      assignedQueueIds,
      'assignedQueueIds',
      min: 0,
      max: _maxQueuesPerStaff,
    );
    _requireAdminOrg(caller, target);
    final member = _staffMember(target, uid);
    _requireActiveQueues(target, queueIds);
    member.assignedQueueIds = queueIds;
    _announceMembership(uid, orgId: target, assignedQueueIds: queueIds);
    _directory.orgChanges.add(target);
    return _staffView(member);
  }

  /// API-10 `manageStaffMember` with `action: "remove"`.
  void removeStaffMember(
    CallerIdentity caller, {
    required String orgId,
    required String staffUid,
  }) {
    _requireProvider(caller);
    final target = _resource(orgId, 'orgId');
    final uid = _resource(staffUid, 'staffUid');
    if (uid == caller.uid) throw _invalid('staffUid');
    _requireAdminOrg(caller, target);
    _staffMember(target, uid);
    _directory.staff.remove(uid);
    _announceMembership(uid, orgId: null);
    _directory.orgChanges.add(target);
  }

  /// API-11 `createQueue`.
  QueueConfig createQueue(
    CallerIdentity caller, {
    required String requestId,
    required String orgId,
    String? nameAr,
    String? nameEn,
    String? prefix,
    int? defaultServiceMinutes,
    int? alertThreshold,
    int? graceTimerMinutes,
    int? capacityCap,
  }) {
    _requireProvider(caller);
    final id = _requestId(requestId);
    final target = _resource(orgId, 'orgId');
    final arabic = _optionalName(nameAr, 'nameAr', 60);
    final english = _optionalName(nameEn, 'nameEn', 60);
    if (arabic == null && english == null) throw _invalid('nameAr');
    final queuePrefix = _prefix(prefix ?? 'A');
    final serviceMinutes = _range(
      defaultServiceMinutes ?? 5,
      'defaultServiceMinutes',
      1,
      120,
    );
    final threshold = _range(alertThreshold ?? 2, 'alertThreshold', 1, 10);
    final grace = _range(graceTimerMinutes ?? 3, 'graceTimerMinutes', 1, 10);
    final cap = capacityCap == null
        ? null
        : _range(capacityCap, 'capacityCap', 10, 500);
    _requireAdminOrg(caller, target);
    final replay = _replayed<QueueConfig>(caller, id, 'createQueue', target);
    if (replay != null) return replay;
    final active = _orgQueues(target).where((q) => !q.config.archived);
    if (active.length >= _maxActiveQueues) {
      throw const ApiFailure(errorCode: 'queue_cap_reached');
    }
    if (active.any((queue) => queue.config.prefix == queuePrefix)) {
      throw const ApiFailure(errorCode: 'prefix_already_used');
    }
    final now = _now;
    final code = _newQueueCode();
    final queueId =
        'que_${(++_directory.nextQueue).toString().padLeft(10, '0')}';
    final queue = _QueueState(
      QueueConfig(
        queueId: queueId,
        orgId: target,
        nameAr: arabic,
        nameEn: english,
        prefix: queuePrefix,
        fallbackCode: code,
        qrUrl: '${FakeBackend._hostingOrigin}/q/$code',
        status: QueueStatus.closed,
        archived: false,
        defaultServiceMinutes: serviceMinutes,
        alertThreshold: threshold,
        graceTimerMinutes: grace,
        capacityCap: cap,
        effectiveAvgServiceMinutes: serviceMinutes.toDouble(),
        currentSessionId: null,
        createdAt: now,
        updatedAt: now,
      ),
    );
    _queues[queueId] = queue;
    final created = _configView(queue);
    _remember(caller, id, 'createQueue', target, created);
    _directory.orgChanges.add(target);
    return created;
  }

  /// API-12 `updateQueueConfig`.
  QueueConfig updateQueueConfig(
    CallerIdentity caller, {
    required String orgId,
    required String queueId,
    FieldPatch<String?> nameAr = const FieldPatch.keep(),
    FieldPatch<String?> nameEn = const FieldPatch.keep(),
    String? prefix,
    int? defaultServiceMinutes,
    int? alertThreshold,
    int? graceTimerMinutes,
    FieldPatch<int?> capacityCap = const FieldPatch.keep(),
  }) {
    _requireProvider(caller);
    final target = _resource(orgId, 'orgId');
    final id = _resource(queueId, 'queueId');
    final newAr = switch (nameAr) {
      FieldSet(:final value) => _optionalName(value, 'nameAr', 60),
      FieldKept() => null,
    };
    final newEn = switch (nameEn) {
      FieldSet(:final value) => _optionalName(value, 'nameEn', 60),
      FieldKept() => null,
    };
    final newPrefix = prefix == null ? null : _prefix(prefix);
    final newService = defaultServiceMinutes == null
        ? null
        : _range(defaultServiceMinutes, 'defaultServiceMinutes', 1, 120);
    final newThreshold = alertThreshold == null
        ? null
        : _range(alertThreshold, 'alertThreshold', 1, 10);
    final newGrace = graceTimerMinutes == null
        ? null
        : _range(graceTimerMinutes, 'graceTimerMinutes', 1, 10);
    final newCap = switch (capacityCap) {
      FieldSet(:final value) =>
        value == null ? null : _range(value, 'capacityCap', 10, 500),
      FieldKept() => null,
    };
    _requireAdminOrg(caller, target);
    final queue = _orgQueue(target, id);
    final current = queue.config;
    final arabic = nameAr is FieldSet<String?> ? newAr : current.nameAr;
    final english = nameEn is FieldSet<String?> ? newEn : current.nameEn;
    if (arabic == null && english == null) throw _invalid('nameAr');
    final nextPrefix = newPrefix ?? current.prefix;
    if (nextPrefix != current.prefix) {
      if (queue.status != QueueStatus.closed) {
        throw const ApiFailure(errorCode: 'prefix_locked_while_open');
      }
      final taken = _orgQueues(target).any(
        (other) =>
            !other.config.archived &&
            other.config.queueId != id &&
            other.config.prefix == nextPrefix,
      );
      if (taken) throw const ApiFailure(errorCode: 'prefix_already_used');
    }
    final nextService = newService ?? current.defaultServiceMinutes;
    final nextCap = capacityCap is FieldSet<int?>
        ? newCap
        : current.capacityCap;
    final next = _configWith(
      current,
      nameAr: FieldPatch.set(arabic),
      nameEn: FieldPatch.set(english),
      prefix: nextPrefix,
      defaultServiceMinutes: nextService,
      alertThreshold: newThreshold ?? current.alertThreshold,
      graceTimerMinutes: newGrace ?? current.graceTimerMinutes,
      capacityCap: FieldPatch.set(nextCap),
      // The fake never adapts the average, so it is always in cold start.
      effectiveAvgServiceMinutes: nextService != current.defaultServiceMinutes
          ? nextService.toDouble()
          : current.effectiveAvgServiceMinutes,
    );
    if (_sameSettings(current, next)) return _configView(queue);
    queue.config = next;
    _publishProjection(queue);
    _directory.orgChanges.add(target);
    return _configView(queue);
  }

  /// API-13 `regenerateQueueCode`.
  RegenerateQueueCodeResult regenerateQueueCode(
    CallerIdentity caller, {
    required String orgId,
    required String queueId,
  }) {
    _requireProvider(caller);
    final target = _resource(orgId, 'orgId');
    final id = _resource(queueId, 'queueId');
    _requireAdminOrg(caller, target);
    final queue = _orgQueue(target, id);
    final code = _newQueueCode();
    queue.config = _configWith(
      queue.config,
      fallbackCode: code,
      qrUrl: '${FakeBackend._hostingOrigin}/q/$code',
    );
    queue.updatedAt = _now;
    _directory.orgChanges.add(target);
    return RegenerateQueueCodeResult(
      queueId: id,
      fallbackCode: code,
      qrUrl: queue.config.qrUrl,
      updatedAt: queue.updatedAt,
    );
  }

  /// API-14 `archiveQueue`.
  ArchiveQueueResult archiveQueue(
    CallerIdentity caller, {
    required String orgId,
    required String queueId,
  }) {
    _requireProvider(caller);
    final target = _resource(orgId, 'orgId');
    final id = _resource(queueId, 'queueId');
    _requireAdminOrg(caller, target);
    final queue = _orgQueue(target, id, includeArchived: true);
    if (queue.config.archived) {
      return ArchiveQueueResult(queueId: id, updatedAt: queue.updatedAt);
    }
    if (_hasActiveState(queue)) {
      throw const ApiFailure(errorCode: 'queues_not_closed');
    }
    queue.config = _configWith(queue.config, archived: true);
    queue.updatedAt = _now;
    for (final member in _orgStaff(target)) {
      if (member.assignedQueueIds.contains(id)) {
        member.assignedQueueIds = [
          for (final assigned in member.assignedQueueIds)
            if (assigned != id) assigned,
        ];
        _announceMembership(
          member.uid,
          orgId: target,
          assignedQueueIds: member.assignedQueueIds,
        );
      }
    }
    _directory.orgChanges.add(target);
    return ArchiveQueueResult(queueId: id, updatedAt: queue.updatedAt);
  }

  /// API-25 `watchOrganizationAndQueues`.
  Stream<OrganizationAndQueues> watchOrganizationAndQueues(
    CallerIdentity caller,
    String orgId, {
    bool includeArchived = false,
  }) => _watchLive(
    orgId: orgId,
    read: () {
      _requireProvider(caller);
      final target = _resource(orgId, 'orgId');
      final organization = _liveOrg(target);
      final isAdmin = organization.adminUid == caller.uid;
      final member = _directory.staff[caller.uid];
      if (!isAdmin && member?.orgId != target) {
        throw const ApiFailure(errorCode: 'forbidden_org_access');
      }
      final queues = [
        for (final queue in _orgQueues(target))
          if (isAdmin
              ? includeArchived || !queue.config.archived
              : !queue.config.archived &&
                    member!.assignedQueueIds.contains(queue.config.queueId))
            _configView(queue),
      ];
      return OrganizationAndQueues(
        organization: _organizationView(target),
        queues: queues,
      );
    },
  );

  /// API-26 `watchOrganizationTeam` (Admin only).
  Stream<OrganizationTeam> watchOrganizationTeam(
    CallerIdentity caller,
    String orgId,
  ) => _watchLive(
    orgId: orgId,
    read: () {
      _requireProvider(caller);
      final target = _resource(orgId, 'orgId');
      _requireAdminOrg(caller, target);
      final members = _orgStaff(target).toList()
        ..sort((a, b) {
          final byDate = b.joinedAt.compareTo(a.joinedAt);
          return byDate != 0 ? byDate : a.uid.compareTo(b.uid);
        });
      final pending = _pendingInvites(target).toList()
        ..sort((a, b) {
          final byDate = b.createdAt.compareTo(a.createdAt);
          return byDate != 0 ? byDate : b.inviteId.compareTo(a.inviteId);
        });
      return OrganizationTeam(
        staffMembers: members.map(_staffView).toList(),
        pendingInvites: pending,
      );
    },
  );

  // Shared guards, views and helpers.

  void _requireProvider(CallerIdentity caller) {
    if (caller.role != CallerRole.serviceProvider) {
      throw const ApiFailure(errorCode: 'forbidden_role');
    }
  }

  /// The Organization if it exists and has not been soft-deleted.
  Organization _liveOrg(String orgId) {
    final organization = _organizations[orgId];
    if (organization == null ||
        _directory.deletedOrganizations.contains(orgId)) {
      throw const ApiFailure(errorCode: 'not_found');
    }
    return organization;
  }

  /// Live Admin check on every call (AD-05).
  Organization _requireAdminOrg(CallerIdentity caller, String orgId) {
    final organization = _organizations[orgId];
    if (organization == null) throw const ApiFailure(errorCode: 'not_found');
    if (organization.adminUid != caller.uid) {
      throw const ApiFailure(errorCode: 'forbidden_org_access');
    }
    return _liveOrg(orgId);
  }

  /// The Organization the account belongs to as Admin or Staff, if any.
  String? _membershipOrg(String uid) {
    final member = _directory.staff[uid];
    if (member != null) return member.orgId;
    for (final organization in _organizations.values) {
      if (organization.adminUid == uid &&
          !_directory.deletedOrganizations.contains(organization.orgId)) {
        return organization.orgId;
      }
    }
    return null;
  }

  Organization _organizationView(String orgId) {
    final organization = _organizations[orgId]!;
    return Organization(
      orgId: orgId,
      nameAr: organization.nameAr,
      nameEn: organization.nameEn,
      category: organization.category,
      adminUid: organization.adminUid,
      activeQueueCount: _orgQueues(orgId)
          .where((queue) => !queue.config.archived)
          .length,
      staffCount: _orgStaff(orgId).length,
      createdAt: organization.createdAt,
      updatedAt: organization.updatedAt,
    );
  }

  Iterable<_QueueState> _orgQueues(String orgId) {
    final queues =
        _queues.values.where((queue) => queue.config.orgId == orgId).toList()
          ..sort((a, b) {
            final byDate = a.config.createdAt.compareTo(b.config.createdAt);
            return byDate != 0
                ? byDate
                : a.config.queueId.compareTo(b.config.queueId);
          });
    return queues;
  }

  Iterable<_StaffRecord> _orgStaff(String orgId) =>
      _directory.staff.values.where((member) => member.orgId == orgId);

  _StaffRecord _staffMember(String orgId, String uid) {
    final member = _directory.staff[uid];
    if (member == null || member.orgId != orgId) {
      throw const ApiFailure(errorCode: 'not_found');
    }
    return member;
  }

  StaffMember _staffView(_StaffRecord member) => StaffMember(
    uid: member.uid,
    displayName: member.displayName,
    assignedQueueIds: member.assignedQueueIds,
    joinedAt: member.joinedAt,
  );

  /// Loads a Queue of [orgId] (API.md `loadQueue`).
  _QueueState _orgQueue(
    String orgId,
    String queueId, {
    bool includeArchived = false,
  }) {
    final queue = _queues[queueId];
    if (queue == null) throw const ApiFailure(errorCode: 'not_found');
    if (queue.config.orgId != orgId) {
      throw const ApiFailure(errorCode: 'forbidden_org_access');
    }
    if (queue.config.archived && !includeArchived) {
      throw const ApiFailure(errorCode: 'not_found');
    }
    return queue;
  }

  void _requireActiveQueues(String orgId, List<String> queueIds) {
    for (final queueId in queueIds) {
      final queue = _queues[queueId];
      if (queue == null) throw const ApiFailure(errorCode: 'not_found');
      if (queue.config.orgId != orgId) {
        throw const ApiFailure(errorCode: 'forbidden_org_access');
      }
      if (queue.config.archived) throw _invalid('assignedQueueIds');
    }
  }

  bool _hasActiveState(_QueueState queue) =>
      queue.status != QueueStatus.closed ||
      queue.activeTicketId != null ||
      queue.waitingTicketIds.isNotEmpty;

  bool _isPending(StaffInvite invite) =>
      invite.status == StaffInviteStatus.pending &&
      invite.expiresAt.isAfter(_now);

  Iterable<StaffInvite> _pendingInvites(String orgId) => _directory
      .invites
      .values
      .where((invite) => invite.orgId == orgId && _isPending(invite));

  QueueConfig _configView(_QueueState queue) => _configWith(
    queue.config,
    status: queue.status,
    currentSessionId: FieldPatch.set(queue.sessionId),
    updatedAt: queue.updatedAt,
  );

  QueueConfig _configWith(
    QueueConfig config, {
    FieldPatch<String?> nameAr = const FieldPatch.keep(),
    FieldPatch<String?> nameEn = const FieldPatch.keep(),
    String? prefix,
    String? fallbackCode,
    String? qrUrl,
    QueueStatus? status,
    bool? archived,
    int? defaultServiceMinutes,
    int? alertThreshold,
    int? graceTimerMinutes,
    FieldPatch<int?> capacityCap = const FieldPatch.keep(),
    double? effectiveAvgServiceMinutes,
    FieldPatch<String?> currentSessionId = const FieldPatch.keep(),
    DateTime? updatedAt,
  }) => QueueConfig(
    queueId: config.queueId,
    orgId: config.orgId,
    nameAr: nameAr.or(config.nameAr),
    nameEn: nameEn.or(config.nameEn),
    prefix: prefix ?? config.prefix,
    fallbackCode: fallbackCode ?? config.fallbackCode,
    qrUrl: qrUrl ?? config.qrUrl,
    status: status ?? config.status,
    archived: archived ?? config.archived,
    defaultServiceMinutes:
        defaultServiceMinutes ?? config.defaultServiceMinutes,
    alertThreshold: alertThreshold ?? config.alertThreshold,
    graceTimerMinutes: graceTimerMinutes ?? config.graceTimerMinutes,
    capacityCap: capacityCap.or(config.capacityCap),
    effectiveAvgServiceMinutes:
        effectiveAvgServiceMinutes ?? config.effectiveAvgServiceMinutes,
    currentSessionId: currentSessionId.or(config.currentSessionId),
    createdAt: config.createdAt,
    updatedAt: updatedAt ?? config.updatedAt,
  );

  bool _sameSettings(QueueConfig a, QueueConfig b) =>
      a.nameAr == b.nameAr &&
      a.nameEn == b.nameEn &&
      a.prefix == b.prefix &&
      a.defaultServiceMinutes == b.defaultServiceMinutes &&
      a.alertThreshold == b.alertThreshold &&
      a.graceTimerMinutes == b.graceTimerMinutes &&
      a.capacityCap == b.capacityCap;

  void _announceMembership(
    String uid, {
    required String? orgId,
    bool isAdmin = false,
    List<String> assignedQueueIds = const [],
  }) {
    _directory.membershipChanges.add((
      uid: uid,
      orgId: orgId,
      isAdmin: isAdmin,
      assignedQueueIds: List.unmodifiable(assignedQueueIds),
    ));
  }

  /// Fixed 60 second window of redeem attempts per account (TR-15).
  void _consumeRedeemAttempt(String uid) {
    final now = _now;
    final window = _directory.redeemWindows[uid];
    if (window == null || !window.expiresAt.isAfter(now)) {
      _directory.redeemWindows[uid] = (
        expiresAt: now.add(const Duration(minutes: 1)),
        count: 1,
      );
      return;
    }
    if (window.count >= _redeemAttemptLimit) {
      throw ApiFailure(
        errorCode: 'rate_limited',
        params: {'retryAfterSeconds': _remainingSeconds(window.expiresAt, now)},
      );
    }
    _directory.redeemWindows[uid] = (
      expiresAt: window.expiresAt,
      count: window.count + 1,
    );
  }

  // Idempotency (DB-15): keyed by caller so UUIDs never cross accounts.

  T? _replayed<T extends Object>(
    CallerIdentity caller,
    String requestId,
    String operation,
    String scope,
  ) {
    final key = (caller.uid, requestId);
    final record = _directory.idempotency[key];
    if (record == null) return null;
    if (!record.expiresAt.isAfter(_now)) {
      _directory.idempotency.remove(key);
      return null;
    }
    if (record.operation != operation || record.scope != scope) {
      throw _invalid('requestId');
    }
    return record.snapshot as T;
  }

  void _remember(
    CallerIdentity caller,
    String requestId,
    String operation,
    String scope,
    Object snapshot,
  ) {
    _directory.idempotency[(caller.uid, requestId)] = _Idempotent(
      operation: operation,
      scope: scope,
      expiresAt: _now.add(_idempotencyLifetime),
      snapshot: snapshot,
    );
  }

  // Codes.

  String _newInviteCode() {
    while (true) {
      final code = _randomCode(_inviteCodeAlphabet, 8);
      if (_directory.invites.values.every(
        (invite) => invite.inviteCode != code,
      )) {
        return code;
      }
    }
  }

  String _newQueueCode() {
    while (true) {
      final code = _randomCode(_queueCodeAlphabet, 6);
      if (_queues.values.every((queue) => queue.config.fallbackCode != code)) {
        return code;
      }
    }
  }

  String _randomCode(String alphabet, int length) => String.fromCharCodes([
    for (var i = 0; i < length; i++)
      alphabet.codeUnitAt(_directory.random.nextInt(alphabet.length)),
  ]);

  // Live reads: re-evaluated (and re-authorized) on every relevant change.

  Stream<T> _watchLive<T>({
    String? orgId,
    String? queueId,
    required T Function() read,
  }) => Stream.multi((controller) {
    final subscriptions = <StreamSubscription<Object?>>[];
    void stop() {
      for (final subscription in subscriptions) {
        unawaited(subscription.cancel());
      }
      subscriptions.clear();
    }

    void emit() {
      try {
        controller.add(read());
      } on ApiFailure catch (failure) {
        stop();
        controller.addError(failure);
        unawaited(controller.close());
      }
    }

    subscriptions
      ..add(
        _directory.orgChanges.stream
            .where((changed) => orgId == null || changed == orgId)
            .listen((_) => emit()),
      )
      ..add(
        _projectionChanges.stream
            .where(
              (projection) =>
                  (orgId == null || projection.orgId == orgId) &&
                  (queueId == null || projection.queueId == queueId),
            )
            .listen((_) => emit()),
      );
    controller.onCancel = stop;
    emit();
  }, isBroadcast: true);
}

// Input validation shared by the Organization and Queue Ops commands.

ApiFailure _invalid(String field) =>
    ApiFailure(errorCode: 'invalid_input', params: {'field': field});

String _requestId(String raw) {
  final value = raw.trim();
  if (!isUuidV4(value)) throw _invalid('requestId');
  return value;
}

String _resource(String raw, String field) {
  final value = raw.trim();
  if (value == '.' ||
      value == '..' ||
      _controlCharacter.hasMatch(value) ||
      !_resourceId.hasMatch(value)) {
    throw _invalid(field);
  }
  return value;
}

List<String> _resourceList(
  List<String> raw,
  String field, {
  required int min,
  required int max,
}) {
  final values = [for (final item in raw) _resource(item, field)];
  if (values.length < min ||
      values.length > max ||
      values.toSet().length != values.length) {
    throw _invalid(field);
  }
  return values;
}

String? _optionalName(String? raw, String field, int maxLength) {
  if (raw == null) return null;
  final value = raw.trim();
  if (value.length < 2 ||
      value.length > maxLength ||
      _controlCharacter.hasMatch(value)) {
    throw _invalid(field);
  }
  return value;
}

String? _optionalEmail(String? raw) {
  if (raw == null) return null;
  final value = raw.trim();
  if (value.isEmpty ||
      value.length > 254 ||
      _controlCharacter.hasMatch(raw) ||
      !_emailAddress.hasMatch(value)) {
    throw _invalid('email');
  }
  return value;
}

String _prefix(String raw) {
  final value = raw.trim().toUpperCase();
  if (!_prefixFormat.hasMatch(value)) throw _invalid('prefix');
  return value;
}

int _range(int value, String field, int min, int max) {
  if (value < min || value > max) throw _invalid(field);
  return value;
}
