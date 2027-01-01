import 'package:dawr/core/core.dart';
import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/core/data/fake_connectivity.dart';
import 'package:dawr/core/data/fake_startup_config_repository.dart';
import 'package:dawr/core/data/platform_connectivity.dart';
import 'package:dawr/core/presentation/fake_backend_provider.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/queue_ops/queue_ops.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Lets the panel force the app offline on top of the device's real network.
final devScenarioConnectivity = connectivitySourceProvider.overrideWith((ref) {
  final connectivity = FakeConnectivity(PlatformConnectivity());
  ref.onDispose(connectivity.close);
  return connectivity;
});

/// The Queue the demo Customer last had a Ticket in. It outlives the open panel
/// and role switches, so a Queue paused there can still be resumed.
final class _LastCustomerQueue {
  String queueId = FakeBackend.primaryQueueId;
}

final _lastCustomerQueueProvider = Provider((_) => _LastCustomerQueue());

/// The signed-in person's Queue: the Customer's oldest active Ticket (or their
/// last one), the Staff member's first assignment, else the seeded one.
final _currentQueueIdProvider = StreamProvider.autoDispose<String>((ref) {
  switch (ref.watch(sessionStateProvider)) {
    case SessionCustomer(:final user):
      final last = ref.watch(_lastCustomerQueueProvider);
      return ref
          .watch(fakeBackendProvider)
          .watchCustomerActiveTickets(user.uid)
          .map(
            (tickets) => last.queueId =
                tickets.active.firstOrNull?.queueId ?? last.queueId,
          );
    case SessionStaff(:final profile):
      final selected = ref.watch(staffSelectedQueueProvider);
      return Stream.value(
        profile.assignedQueueIds.contains(selected)
            ? selected!
            : profile.assignedQueueIds.firstOrNull ??
                  FakeBackend.primaryQueueId,
      );
    default:
      return Stream.value(FakeBackend.primaryQueueId);
  }
});

final _currentQueueProvider = StreamProvider.autoDispose<PublicQueueProjection>(
  (ref) async* {
    final queueId = await ref.watch(_currentQueueIdProvider.future);
    yield* ref.watch(fakeBackendProvider).watchPublicQueueProjection(queueId);
  },
);

/// Debug-only controls that drive the shared fakes while the app keeps running
/// behind them (SPEC-3.1.9). It wraps the startup gate, so a tester can always
/// leave the offline and maintenance states again.
class DevScenarioPanel extends StatefulWidget {
  const DevScenarioPanel({required this.child, super.key});

  final Widget child;

  @override
  State<DevScenarioPanel> createState() => _DevScenarioPanelState();
}

class _DevScenarioPanelState extends State<DevScenarioPanel> {
  bool _open = false;

  void _toggle() => setState(() => _open = !_open);

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      widget.child,
      if (_open)
        Align(
          alignment: Alignment.bottomCenter,
          child: _Controls(onClose: _toggle),
        )
      else
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: _OpenHandle(onPressed: _toggle),
        ),
    ],
  );
}

class _OpenHandle extends StatelessWidget {
  const _OpenHandle({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.inverseSurface,
      borderRadius: const BorderRadiusDirectional.horizontal(
        start: Radius.circular(PaperPassMetrics.largeRadius),
      ),
      child: IconButton(
        color: scheme.onInverseSurface,
        onPressed: onPressed,
        // A tooltip needs an Overlay, which only exists below the Navigator.
        icon: Icon(
          Icons.tune_rounded,
          semanticLabel: AppLocalizations.of(context)!.devScenariosOpen,
        ),
      ),
    );
  }
}

class _Controls extends ConsumerStatefulWidget {
  const _Controls({required this.onClose});

  final VoidCallback onClose;

  @override
  ConsumerState<_Controls> createState() => _ControlsState();
}

class _ControlsState extends ConsumerState<_Controls> {
  String? _failure;

  void _runOnQueue(void Function(FakeBackend backend) command) {
    if (!ref.read(offlineGuardProvider).canMutate) return;
    String? failure;
    try {
      command(ref.read(fakeBackendProvider));
    } on ApiFailure catch (error) {
      failure = errorPresenterFor(AppLocalizations.of(context)!).present(error);
    }
    setState(() => _failure = failure);
  }

  FakeConnectivity get _connectivity =>
      ref.read(connectivitySourceProvider) as FakeConnectivity;

  void _setMaintenance(bool enabled) {
    final repo = ref.read(startupConfigRepositoryProvider);
    if (repo is! FakeStartupConfigRepository) return;
    final current =
        ref.read(startupConfigProvider).value ?? StartupConfig.defaults;
    repo.setActivated(
      StartupConfig(
        maintenanceEnabled: enabled,
        maintenanceMessageAr: current.maintenanceMessageAr,
        maintenanceMessageEn: current.maintenanceMessageEn,
        minSupportedBuildNumber: current.minSupportedBuildNumber,
        updateDownloadUrl: current.updateDownloadUrl,
      ),
    );
    ref.invalidate(startupConfigProvider);
  }

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final persona = _Persona.of(ref.watch(sessionStateProvider));
    final (:isOffline, :canMutate, readFailed: _, lastSyncedAt: _) = ref.watch(
      offlineGuardProvider,
    );
    final queue = ref.watch(_currentQueueProvider).value;
    final isPaused = queue?.status == QueueStatus.paused;
    VoidCallback? onQueue(void Function(FakeBackend, String) command) =>
        queue == null || !canMutate
        ? null
        : () => _runOnQueue((backend) => command(backend, queue.queueId));
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * .5,
      ),
      child: Material(
        key: const Key('dev_scenario_panel'),
        color: theme.colorScheme.surface,
        elevation: 3,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(PaperPassMetrics.passRadius),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsetsDirectional.only(
                  start: PaperPassMetrics.pageMargin,
                  end: PaperPassMetrics.sm,
                  top: PaperPassMetrics.sm,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(
                          messages.devScenariosTitle,
                          style: theme.textTheme.titleMedium,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: widget.onClose,
                      icon: Icon(
                        Icons.close_rounded,
                        semanticLabel: messages.devScenariosClose,
                      ),
                    ),
                  ],
                ),
              ),
              Flexible(
                child: SingleChildScrollView(
                  primary: false,
                  padding: const EdgeInsets.fromLTRB(
                    PaperPassMetrics.pageMargin,
                    0,
                    PaperPassMetrics.pageMargin,
                    PaperPassMetrics.md,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        messages.devRoleHeading,
                        style: theme.textTheme.labelLarge,
                      ),
                      Wrap(
                        spacing: PaperPassMetrics.sm,
                        children: [
                          for (final option in _Persona.values)
                            ChoiceChip(
                              label: Text(option.label(messages)),
                              selected: option == persona,
                              onSelected: isOffline
                                  ? null
                                  : (_) {
                                      setState(() => _failure = null);
                                      option.signIn(
                                        ref,
                                        language: messages.localeName,
                                      );
                                    },
                            ),
                        ],
                      ),
                      const _VerifyEmailControl(),
                      const SizedBox(height: PaperPassMetrics.sm),
                      const _GoogleSignInControls(),
                      const SizedBox(height: PaperPassMetrics.sm),
                      const _InviteEmailControls(),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(messages.devOffline),
                        value: _connectivity.forcedOffline,
                        onChanged: (value) =>
                            setState(() => _connectivity.forcedOffline = value),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(messages.devMaintenance),
                        value:
                            ref
                                .watch(startupConfigProvider)
                                .value
                                ?.maintenanceEnabled ??
                            false,
                        onChanged:
                            ref.watch(startupConfigRepositoryProvider)
                                is FakeStartupConfigRepository
                            ? _setMaintenance
                            : null,
                      ),
                      Text(
                        messages.devCurrentQueue,
                        style: theme.textTheme.labelLarge,
                      ),
                      if (queue != null)
                        Text(
                          BilingualName(
                            arabic: queue.queueNameAr,
                            english: queue.queueNameEn,
                          ).resolveLocalized(messages),
                        ),
                      const SizedBox(height: PaperPassMetrics.sm),
                      Wrap(
                        spacing: PaperPassMetrics.sm,
                        runSpacing: PaperPassMetrics.sm,
                        children: [
                          DawrSecondaryButton(
                            label: messages.staffActionCallNext,
                            onPressed: onQueue(
                              (backend, id) => backend.callNext(id),
                            ),
                          ),
                          DawrSecondaryButton(
                            label: messages.devSkip,
                            onPressed: onQueue(
                              (backend, id) => backend.skip(id),
                            ),
                          ),
                          DawrSecondaryButton(
                            label: isPaused
                                ? messages.staffActionResume
                                : messages.staffActionPause,
                            onPressed: onQueue(
                              (backend, id) => backend.setQueueStatus(
                                id,
                                isPaused
                                    ? QueueStatus.open
                                    : QueueStatus.paused,
                              ),
                            ),
                          ),
                          DawrSecondaryButton(
                            label: messages.devAutoClose,
                            onPressed: onQueue(
                              (backend, id) => backend.autoCloseServing(id),
                            ),
                          ),
                          DawrSecondaryButton(
                            label: messages.devDailyReset,
                            onPressed: !canMutate
                                ? null
                                : () => _runOnQueue(
                                    (backend) => backend.runDailyReset(),
                                  ),
                          ),
                        ],
                      ),
                      if (_failure case final failure?)
                        Semantics(
                          liveRegion: true,
                          child: Text(
                            failure,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: theme.colorScheme.error,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Opens the signed-in account's verification link, as the person would in
/// their inbox. It only configures the fake, so it works offline too, and the
/// app moves on only after "Check again".
class _VerifyEmailControl extends ConsumerStatefulWidget {
  const _VerifyEmailControl();

  @override
  ConsumerState<_VerifyEmailControl> createState() =>
      _VerifyEmailControlState();
}

class _VerifyEmailControlState extends ConsumerState<_VerifyEmailControl> {
  @override
  Widget build(BuildContext context) {
    final email = ref.watch(authStateProvider).value?.email;
    final auth = ref.watch(authRepositoryProvider) as FakeAuthRepository;
    return DawrSecondaryButton(
      label: AppLocalizations.of(context)!.devVerifyEmail,
      onPressed: email == null || auth.isEmailVerified(email)
          ? null
          : () => setState(() => auth.markEmailVerified(email)),
    );
  }
}

/// What the next Google sign-in on the fake does. It only configures the fake,
/// so it works offline too.
class _GoogleSignInControls extends ConsumerStatefulWidget {
  const _GoogleSignInControls();

  @override
  ConsumerState<_GoogleSignInControls> createState() =>
      _GoogleSignInControlsState();
}

class _GoogleSignInControlsState extends ConsumerState<_GoogleSignInControls> {
  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final provider = PaperPassFormat(messages.localeName).identifier('Google');
    // The fake uses up a chosen outcome during a submission.
    ref.watch(accountEntryProvider);
    final auth = ref.watch(authRepositoryProvider) as FakeAuthRepository;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          messages.devGoogleHeading(provider),
          style: Theme.of(context).textTheme.labelLarge,
        ),
        Wrap(
          spacing: PaperPassMetrics.sm,
          children: [
            for (final outcome in GoogleSignInOutcome.values)
              ChoiceChip(
                label: Text(switch (outcome) {
                  GoogleSignInOutcome.signedIn => messages.devGoogleSignsIn,
                  GoogleSignInOutcome.canceled => messages.devGoogleCanceled,
                  GoogleSignInOutcome.declined => messages.devGoogleDeclined,
                  GoogleSignInOutcome.failed => messages.devGoogleFailed,
                }),
                selected: outcome == auth.nextGoogleOutcome,
                onSelected: (_) =>
                    setState(() => auth.nextGoogleOutcome = outcome),
              ),
          ],
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(messages.devGoogleNoName(provider)),
          value: !auth.googleSharesName,
          onChanged: (value) => setState(() => auth.googleSharesName = !value),
        ),
      ],
    );
  }
}

/// What the next Staff invite email on the fake does (API-07, EXT-03). It only
/// configures the fake, so it works offline too.
class _InviteEmailControls extends ConsumerStatefulWidget {
  const _InviteEmailControls();

  @override
  ConsumerState<_InviteEmailControls> createState() =>
      _InviteEmailControlsState();
}

class _InviteEmailControlsState extends ConsumerState<_InviteEmailControls> {
  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final dispatcher = ref.watch(fakeBackendProvider).inviteEmail;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          messages.devInviteEmailHeading,
          style: Theme.of(context).textTheme.labelLarge,
        ),
        Wrap(
          spacing: PaperPassMetrics.sm,
          children: [
            for (final outcome in InviteEmailOutcome.values)
              ChoiceChip(
                label: Text(switch (outcome) {
                  InviteEmailOutcome.sent => messages.devInviteEmailSent,
                  InviteEmailOutcome.failed => messages.devInviteEmailFailed,
                  InviteEmailOutcome.timedOut =>
                    messages.devInviteEmailTimedOut,
                  InviteEmailOutcome.sentButUnrecorded =>
                    messages.devInviteEmailUnrecorded,
                }),
                selected: outcome == dispatcher.outcome,
                onSelected: (_) => setState(() => dispatcher.outcome = outcome),
              ),
          ],
        ),
      ],
    );
  }
}

/// One synthetic account per session state the router separates, except for an
/// unverified provider, whom registering with email creates.
enum _Persona {
  signedOut,
  newAccount,
  customer,
  newProvider,
  staff,
  admin;

  static _Persona? of(SessionState session) => switch (session) {
    SessionLoading() || SessionCheckFailed() => null,
    SessionSignedOut() => signedOut,
    SessionNeedsRole() => newAccount,
    SessionCustomer() => customer,
    SessionProviderUnverified() || SessionProviderNeedsOrg() => newProvider,
    SessionStaff() => staff,
    SessionAdmin() => admin,
  };

  String label(AppLocalizations messages) => switch (this) {
    signedOut => messages.devRoleSignedOut,
    newAccount => messages.devRoleNewAccount,
    customer => messages.devRoleCustomer,
    newProvider => messages.devRoleNewProvider,
    staff => messages.devRoleStaff,
    admin => messages.devRoleAdmin,
  };

  void signIn(WidgetRef ref, {required String language}) {
    final auth = ref.read(authRepositoryProvider) as FakeAuthRepository;
    if (this == signedOut) return auth.setActiveSession();
    final now = ref.read(clockProvider).now();
    final uid = this == admin ? FakeBackend.primaryAdminUid : 'dev_$name';
    final isMember = this == staff || this == admin;
    auth.setActiveSession(
      user: AuthUser(
        uid: uid,
        email: '$uid@example.com',
        emailVerified: true,
        lastAuthAt: now,
      ),
      profile: this == newAccount
          ? null
          : UserAccount(
              uid: uid,
              role: this == customer
                  ? AccountRole.customer
                  : AccountRole.serviceProvider,
              displayName: 'Demo $name',
              language: language,
              orgId: isMember ? FakeBackend.primaryOrgId : null,
              memberRole: switch (this) {
                staff => MemberRole.staff,
                admin => MemberRole.admin,
                _ => null,
              },
              assignedQueueIds: [
                if (this == staff) ...const [
                  FakeBackend.primaryQueueId,
                  FakeBackend.secondaryQueueId,
                ],
              ],
              hasFcmToken: false,
              createdAt: now,
              updatedAt: now,
            ),
    );
  }
}
