import 'dart:async';

import 'package:dawr/core/core.dart';
import 'package:dawr/features/analytics/analytics.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/customer_ticket/customer_ticket.dart';
import 'package:dawr/features/organization/organization.dart';
import 'package:dawr/features/queue_ops/queue_ops.dart';
import 'package:dawr/features/reviews/reviews.dart';
import 'package:dawr/features/settings/settings.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:dawr/routing/role_shells.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Optional initial route override used by app-seam deep-link tests.
final initialRouteProvider = Provider<String>((ref) => AppRoutes.launch);

/// The session as the router sees it: a Customer is still loading until it is
/// known whether alerts need explaining, so Home never shows first.
final _routerSessionProvider = Provider<SessionState>((ref) {
  final session = ref.watch(sessionStateProvider);
  SessionState? holdIfSameUser(
    SessionState? held, {
    bool duringLoading = false,
  }) {
    if (held == null ||
        session is SessionSignedOut ||
        session is SessionCheckFailed ||
        (!duringLoading && session is SessionLoading)) {
      return null;
    }
    final liveUid = session.profile?.uid;
    final heldUid = held.profile?.uid;
    if (liveUid != null && heldUid != null && liveUid != heldUid) {
      return null;
    }
    if (!duringLoading && liveUid != heldUid) return null;
    return held;
  }

  final heldInviteSession = holdIfSameUser(
    ref.watch(inviteJoinProvider.select((invite) => invite.heldSession)),
  );
  if (heldInviteSession != null) return heldInviteSession;

  final heldOrgDeletionSession = holdIfSameUser(
    ref.watch(
      organizationDeletionProvider.select((deletion) => deletion.heldSession),
    ),
    duringLoading: true,
  );
  if (heldOrgDeletionSession != null) return heldOrgDeletionSession;
  // Watched whoever is signed in, so both are read as the app starts.
  final accessRead = ref.watch(
    notificationAccessProvider.select((access) => access.hasValue),
  );
  final explainedRead = ref.watch(
    alertsExplainedProvider.select((explained) => explained.hasValue),
  );
  return session is SessionCustomer && !(accessRead && explainedRead)
      ? const SessionLoading()
      : session;
});

/// Application `go_router` enforcing locked role-separated shells and live
/// re-routing on Auth and API-22 profile/membership changes (SPEC-3.1.4).
final appRouterProvider = Provider<GoRouter>((ref) {
  final rootNavigatorKey = GlobalKey<NavigatorState>(debugLabel: 'root');
  final refreshNotifier = _RouterRefreshNotifier();
  final initialRoute = ref.read(initialRouteProvider);
  String? pendingLocation = initialRoute == AppRoutes.launch
      ? null
      : initialRoute;

  late final GoRouter router;

  bool hasChosenRole() => ref.read(registrationDraftProvider).role != null;
  bool hasReceipt() => ref.read(accountDeletionProvider) is DeletionReceipt;
  bool hasInviteReceipt() => ref.read(inviteJoinProvider) is InviteJoinReceipt;
  bool hasOrgDeletedReceipt() =>
      ref.read(organizationDeletionProvider) is OrganizationDeletionReceipt;
  String? lastStaffUid;

  /// Rebuilds the stack as [location] with Welcome beneath it.
  void openOverWelcome(String location) {
    router.go(AppRoutes.welcome);
    unawaited(router.push(location));
  }

  ref.listen<SessionState>(_routerSessionProvider, (previous, next) {
    if (previous is SessionStaff) {
      lastStaffUid = previous.profile.uid;
    }
    if (next is SessionLoading) {
      refreshNotifier.refresh();
      return;
    }
    if (next is SessionSignedOut && hasReceipt()) {
      lastStaffUid = null;
      router.go(AppRoutes.accountDeleted);
      return;
    }
    if ((next is SessionProviderNeedsOrg ||
            next is SessionProviderUnverified) &&
        hasOrgDeletedReceipt()) {
      lastStaffUid = null;
      rootNavigatorKey.currentState?.popUntil(
        (route) => route.isFirst || route.settings is Page,
      );
      router.go(AppRoutes.providerOrgDeleted);
      return;
    }
    final nextUid = next.profile?.uid;
    if (next is SessionProviderNeedsOrg &&
        lastStaffUid != null &&
        lastStaffUid == nextUid) {
      lastStaffUid = null;
      ref.read(accessEndedNoticeProvider.notifier).markEndedFor(nextUid!);
    } else {
      if (next is! SessionStaff) lastStaffUid = null;
      final noticeUid = ref.read(accessEndedNoticeProvider);
      if (noticeUid != null &&
          (next is SessionSignedOut ||
              next is SessionStaff ||
              next is SessionAdmin ||
              next is SessionCustomer ||
              nextUid != noticeUid)) {
        ref.read(accessEndedNoticeProvider.notifier).clear();
      }
    }
    if (previous is! SessionStaff &&
        next is SessionStaff &&
        hasInviteReceipt()) {
      rootNavigatorKey.currentState?.popUntil(
        (route) => route.isFirst || route.settings is Page,
      );
      router.go(AppRoutes.staffInviteReceipt);
      return;
    }
    if (previous is SessionStaff &&
        next is! SessionStaff &&
        hasInviteReceipt()) {
      scheduleMicrotask(() {
        ref.read(inviteJoinProvider.notifier).dismissReceipt();
      });
    }
    // The one way to the explanation, so that a permission lost later never
    // pulls anyone off a screen.
    if (next is SessionCustomer &&
        previous is! SessionCustomer &&
        ref.read(alertsExplainedProvider).value == false &&
        ref.read(notificationAccessProvider).value ==
            NotificationAccess.denied) {
      pendingLocation = null;
      router.go(AppRoutes.customerAlerts);
      return;
    }
    if (previous is SessionCheckFailed && next is SessionSignedOut) {
      // The person asked to sign in again, perhaps to another account, so the
      // location the failed check was holding no longer applies.
      pendingLocation = null;
      if (router.state.uri.path == AppRoutes.sessionError) {
        openOverWelcome(AppRoutes.signIn);
      } else {
        // Signed out from Settings instead.
        router.go(AppRoutes.welcome);
      }
      return;
    }
    final nextHome = homeRouteForSession(next);
    final prevHome = previous == null ? null : homeRouteForSession(previous);
    // A failed check settles nothing: keep the location for Retry or recovery.
    if ((previous is SessionLoading || previous is SessionCheckFailed) &&
        next is! SessionCheckFailed &&
        pendingLocation != null) {
      final target = pendingLocation!;
      pendingLocation = null;
      final resolved = resolveRoleRedirect(session: next, location: target);
      router.go(resolved ?? target);
      return;
    }
    if (prevHome != null && prevHome != nextHome) {
      // Dismiss any imperative sheets/dialogs first, then replace the full
      // stack so popping can never return to a revoked shell or detail screen.
      rootNavigatorKey.currentState?.popUntil(
        (route) => route.isFirst || route.settings is Page,
      );
      router.go(nextHome);
      return;
    }
    refreshNotifier.refresh();
  });

  router = GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: initialRoute,
    refreshListenable: refreshNotifier,
    redirect: (_, state) {
      final session = ref.read(_routerSessionProvider);
      final location = state.uri.path;
      // Until its outcome is known, a deletion can't be left.
      if (ref.read(accountDeletionProvider).heldSession != null) {
        return location == AppRoutes.deleteAccount
            ? null
            : AppRoutes.deleteAccount;
      }
      final heldOrgDeletion = ref
          .read(organizationDeletionProvider)
          .heldSession;
      if (heldOrgDeletion != null &&
          session is! SessionSignedOut &&
          session is! SessionCheckFailed &&
          (session is SessionLoading ||
              session.profile?.uid == heldOrgDeletion.profile?.uid)) {
        return location == AppRoutes.adminOrgDelete
            ? null
            : AppRoutes.adminOrgDelete;
      }
      if (session is SessionLoading &&
          location != AppRoutes.launch &&
          location != AppRoutes.sessionError) {
        pendingLocation = location;
      }
      return resolveRoleRedirect(session: session, location: location);
    },
    routes: [
      GoRoute(
        path: AppRoutes.launch,
        builder: (context, _) => LaunchScreen(
          reserveSettingsSpace: true,
          status: AppLocalizations.of(context)!.sessionRestoring,
        ),
      ),
      GoRoute(
        path: AppRoutes.sessionError,
        builder: (context, _) => SessionErrorScreen(
          onOpenSettings: () => context.push(AppRoutes.settings),
        ),
      ),
      GoRoute(
        path: AppRoutes.signIn,
        builder: (context, _) => SignInScreen(
          onOpenSettings: () => context.push(AppRoutes.settings),
          // The forms replace each other so Back leaves them in one step.
          // Without a role, start again at the choice instead of stacking a
          // second one above it.
          onCreateAccount: () => hasChosenRole()
              ? context.pushReplacement(AppRoutes.register)
              : openOverWelcome(AppRoutes.roleSelection),
          onForgotPassword: () => context.push(AppRoutes.passwordReset),
        ),
      ),
      GoRoute(
        path: AppRoutes.passwordReset,
        builder: (context, _) => PasswordResetScreen(
          onOpenSettings: () => context.push(AppRoutes.settings),
          // A link straight here has no sign-in beneath it to return to.
          onBackToSignIn: () => context.canPop()
              ? context.pop()
              : openOverWelcome(AppRoutes.signIn),
        ),
      ),
      GoRoute(
        path: AppRoutes.register,
        redirect: (_, _) => hasChosenRole() ? null : AppRoutes.roleSelection,
        builder: (context, _) => RegisterScreen(
          onOpenSettings: () => context.push(AppRoutes.settings),
          onSignIn: () => context.pushReplacement(AppRoutes.signIn),
          // Sign in goes beneath, where a reset leads back to.
          onForgotPassword: () {
            context.pushReplacement(AppRoutes.signIn);
            unawaited(router.push(AppRoutes.passwordReset));
          },
        ),
      ),
      GoRoute(
        path: AppRoutes.welcome,
        builder: (context, _) => WelcomeScreen(
          onOpenSettings: () => context.push(AppRoutes.settings),
          onGetStarted: () => context.push(AppRoutes.roleSelection),
          onSignIn: () => context.push(AppRoutes.signIn),
          onOpenPrivacy: () => context.push(AppRoutes.privacy),
          languageSwitch: const LanguageSwitch(),
        ),
      ),
      GoRoute(
        path: AppRoutes.roleSelection,
        builder: (context, _) => RoleSelectionScreen(
          onOpenSettings: () => context.push(AppRoutes.settings),
          onContinue: () => context.push(AppRoutes.register),
          onSignIn: () => context.push(AppRoutes.signIn),
        ),
      ),
      GoRoute(
        path: AppRoutes.providerOnboarding,
        builder: (context, _) => ProviderOnboardingScreen(
          onOpenSettings: () => context.push(AppRoutes.settings),
          onCreateOrganization: () => context.push(AppRoutes.providerCreateOrg),
          onJoinWithInvite: () => context.push(AppRoutes.providerJoinInvite),
        ),
        routes: [
          GoRoute(
            path: 'create',
            parentNavigatorKey: rootNavigatorKey,
            builder: (context, _) => CreateOrganizationScreen(
              onBack: () => context.canPop()
                  ? context.pop()
                  : context.go(AppRoutes.providerOnboarding),
            ),
          ),
          GoRoute(
            path: 'join',
            parentNavigatorKey: rootNavigatorKey,
            onExit: (_, _) {
              ref.read(inviteJoinProvider.notifier).onLeaveScreen();
              return true;
            },
            builder: (context, _) => JoinWithInviteScreen(
              onBack: () => context.canPop()
                  ? context.pop()
                  : context.go(AppRoutes.providerOnboarding),
            ),
          ),
        ],
      ),
      GoRoute(
        path: AppRoutes.providerOrgDeleted,
        parentNavigatorKey: rootNavigatorKey,
        redirect: (_, _) =>
            hasOrgDeletedReceipt() ? null : AppRoutes.providerOnboarding,
        onExit: (_, _) {
          ref.read(organizationDeletionProvider.notifier).dismissReceipt();
          return true;
        },
        builder: (context, _) => OrganizationDeletedScreen(
          onContinue: () => context.go(AppRoutes.providerOnboarding),
          onDeleteAccount: () {
            context.go(AppRoutes.providerOnboarding);
            unawaited(router.push(AppRoutes.deleteAccount));
          },
        ),
      ),
      GoRoute(
        path: AppRoutes.emailVerification,
        builder: (context, _) => EmailVerificationScreen(
          onOpenSettings: () => context.push(AppRoutes.settings),
        ),
      ),
      GoRoute(
        path: AppRoutes.settings,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, _) => SettingsScreen(
          onOpenPrivacy: () => context.push(AppRoutes.privacy),
          onDeleteAccount: () => context.push(AppRoutes.deleteAccount),
        ),
      ),
      GoRoute(
        path: AppRoutes.deleteAccount,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, _) => DeleteAccountScreen(
          // A deep link has nothing beneath it to return to.
          onClose: () => context.canPop()
              ? context.pop()
              : context.go(
                  homeRouteForSession(ref.read(_routerSessionProvider)),
                ),
          onDeleteOrganization: () => context.push(AppRoutes.adminOrgDelete),
        ),
      ),
      GoRoute(
        path: AppRoutes.accountDeleted,
        redirect: (_, _) => hasReceipt() ? null : AppRoutes.welcome,
        // Leaving it in any way is the end of it. Privacy opens on top.
        onExit: (_, _) {
          ref.read(accountDeletionProvider.notifier).dismissReceipt();
          return true;
        },
        builder: (context, _) => AccountDeletedScreen(
          onSignIn: () => openOverWelcome(AppRoutes.signIn),
          onOpenPrivacy: () => context.push(AppRoutes.privacy),
          onClose: () => context.go(AppRoutes.welcome),
        ),
      ),
      GoRoute(
        path: AppRoutes.privacy,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, _) => PrivacyScreen(
          // A deep link has nothing beneath it to return to.
          onBack: () => context.canPop()
              ? context.pop()
              : context.go(
                  homeRouteForSession(ref.read(_routerSessionProvider)),
                ),
        ),
      ),
      GoRoute(
        path: AppRoutes.customerAlerts,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, _) => AlertsExplanationScreen(
          onContinue: () => context.go(AppRoutes.customerHome),
        ),
      ),
      GoRoute(
        path: AppRoutes.customerReviewPattern,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) {
          final ticketId = state.pathParameters['ticketId']!;
          final from = state.uri.queryParameters['from'];
          final repo = ref.read(customerTicketRepositoryProvider);
          final session = repo == null
              ? null
              : ref.read(ticketSessionProvider(repo));
          final loaded = repo == null
              ? null
              : ref
                    .read(visitHistoryProvider(repo))
                    .items
                    .where((item) => item.ticketId == ticketId)
                    .firstOrNull;
          final ending = session?.endings[ticketId]?.ticket;
          final initialTicket = loaded == null
              ? ending
              : reconcileHistoryTicket(
                  loaded,
                  ending,
                  reviewedInSession:
                      session?.reviewedIds.contains(ticketId) ?? false,
                );
          final alreadyReviewed =
              session?.reviewedIds.contains(ticketId) ?? false;

          void goBack() => switch (from) {
            'ticket' => context.go(AppRoutes.customerTicket(ticketId)),
            'detail' => context.go(AppRoutes.customerHistoryVisit(ticketId)),
            _ => context.go(AppRoutes.customerHistory),
          };

          Future<Ticket?> loadTicket(String id) async {
            if (repo == null) return null;
            final active =
                ref.read(activeTicketsProvider(repo)).value?.data ??
                const <Ticket>[];
            final activeMatch = active
                .where((ticket) => ticket.ticketId == id)
                .firstOrNull;
            if (activeMatch != null) return activeMatch;
            final found = await findFinalizedTicket(
              repo,
              id,
              readOn: () => false,
            );
            return found?.ticket;
          }

          Future<Ticket?> refreshTicket(String id) async {
            if (repo == null) return null;
            final found = await findFinalizedTicket(
              repo,
              id,
              readOn: () => false,
            );
            return found?.ticket;
          }

          return ReviewScreen(
            key: ValueKey((repo, ticketId)),
            ticketId: ticketId,
            initialTicket: initialTicket,
            isAlreadyReviewed: alreadyReviewed,
            loadTicket: loadTicket,
            refreshTicket: refreshTicket,
            onReviewed: (id) {
              if (repo == null) return;
              ref.read(ticketSessionProvider(repo).notifier).markReviewed(id);
              ref.invalidate(
                visitDetailLookupProvider((repository: repo, ticketId: id)),
              );
            },
            onBack: goBack,
            onBackToHistory: () => context.go(AppRoutes.customerHistory),
          );
        },
      ),
      StatefulShellRoute.indexedStack(
        builder: (_, _, navigationShell) =>
            CustomerShellScaffold(navigationShell: navigationShell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.customerHome,
                builder: (context, _) {
                  final messages = AppLocalizations.of(context)!;
                  return RoleTabPlaceholderScreen(
                    title: messages.navCustomerHome,
                    body: messages.customerHomePlaceholder,
                    content: CustomerTickets(
                      // `go`, so a double tap cannot stack two screens.
                      onOpenTicket: (ticketId) =>
                          context.go(AppRoutes.customerTicket(ticketId)),
                      onScanQr: () => context.go(AppRoutes.customerScan),
                      onEnterCode: () => context.go(AppRoutes.customerJoin),
                    ),
                    onOpenSettings: () => context.go(AppRoutes.customerAccount),
                  );
                },
                routes: [
                  GoRoute(
                    path: AppRoutes.customerTicketPattern,
                    parentNavigatorKey: rootNavigatorKey,
                    builder: (context, state) => LiveTicketScreen(
                      ticketId: state.pathParameters['ticketId']!,
                      onBack: () => context.canPop()
                          ? context.pop()
                          : context.go(AppRoutes.customerHome),
                      onHome: () => context.go(AppRoutes.customerHome),
                      onHistory: () => context.go(AppRoutes.customerHistory),
                      onOpenReview: (ticketId) => context.go(
                        AppRoutes.customerReview(ticketId, from: 'ticket'),
                      ),
                    ),
                  ),
                  GoRoute(
                    path: AppRoutes.customerScanPattern,
                    parentNavigatorKey: rootNavigatorKey,
                    builder: (context, _) => ScanQrScreen(
                      onBack: () => context.go(AppRoutes.customerHome),
                      onEnterCode: () => context.go(AppRoutes.customerJoin),
                      // `go` directly to preview with no intermediate step.
                      onValidScan: (url) => context.go(
                        AppRoutes.customerJoinPreview(url, fromScan: true),
                      ),
                    ),
                  ),
                  GoRoute(
                    path: AppRoutes.customerJoinPattern,
                    parentNavigatorKey: rootNavigatorKey,
                    builder: (context, _) => JoinCodeScreen(
                      onBack: () => context.go(AppRoutes.customerHome),
                      // `go`, so a double tap cannot stack two previews.
                      onPreview: (code) =>
                          context.go(AppRoutes.customerJoinPreview(code)),
                    ),
                    routes: [
                      GoRoute(
                        path: AppRoutes.customerJoinPreviewPattern,
                        parentNavigatorKey: rootNavigatorKey,
                        builder: (context, state) {
                          final fromScan =
                              state.uri.queryParameters['from'] == 'scan';
                          return JoinPreviewScreen(
                            codeOrUrl: state.pathParameters['codeOrUrl']!,
                            onBack: () => context.go(
                              fromScan
                                  ? AppRoutes.customerScan
                                  : AppRoutes.customerJoin,
                            ),
                            onRetryScan: fromScan
                                ? () => context.go(AppRoutes.customerScan)
                                : null,
                            onEditCode: () =>
                                context.go(AppRoutes.customerJoin),
                            // Replaces the preview: Back from the Ticket is Home.
                            onOpenTicket: (ticketId) =>
                                context.go(AppRoutes.customerTicket(ticketId)),
                            onViewTickets: () =>
                                context.go(AppRoutes.customerHome),
                          );
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.customerHistory,
                builder: (context, _) => HistoryScreen(
                  onOpenVisit: (ticketId) =>
                      context.go(AppRoutes.customerHistoryVisit(ticketId)),
                  onOpenReview: (ticketId) => context.go(
                    AppRoutes.customerReview(ticketId, from: 'history'),
                  ),
                  onOpenLiveTicket: (ticketId) =>
                      context.go(AppRoutes.customerTicket(ticketId)),
                  onJoinQueue: () => context.go(AppRoutes.customerJoin),
                  onOpenSettings: () => context.go(AppRoutes.customerAccount),
                ),
                routes: [
                  GoRoute(
                    path: AppRoutes.customerHistoryVisitPattern,
                    parentNavigatorKey: rootNavigatorKey,
                    builder: (context, state) => VisitDetailScreen(
                      ticketId: state.pathParameters['ticketId']!,
                      onBack: () => context.canPop()
                          ? context.pop()
                          : context.go(AppRoutes.customerHistory),
                      onOpenLiveTicket: (ticketId) =>
                          context.go(AppRoutes.customerTicket(ticketId)),
                      onOpenReview: (ticketId) => context.go(
                        AppRoutes.customerReview(ticketId, from: 'detail'),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.customerAccount,
                builder: (context, _) => SettingsScreen(
                  onOpenPrivacy: () => context.push(AppRoutes.privacy),
                  onDeleteAccount: () => context.push(AppRoutes.deleteAccount),
                ),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: AppRoutes.staffDesk,
        builder: (context, _) => StaffDeskScreen(
          onOpenSettings: () => context.push(AppRoutes.settings),
          onOpenPoster: (queueId) =>
              context.go(AppRoutes.staffQueuePoster(queueId)),
        ),
        routes: [
          GoRoute(
            path: AppRoutes.staffQueuePosterPattern,
            parentNavigatorKey: rootNavigatorKey,
            builder: (context, state) => Consumer(
              builder: (context, widgetRef, _) {
                final session = widgetRef.watch(sessionStateProvider);
                final staff = switch (session) {
                  SessionStaff(:final profile) => profile,
                  _ => null,
                };
                final orgId = staff?.orgId;
                if (staff == null || orgId == null) {
                  return const SizedBox.shrink();
                }
                return QueuePosterScreen(
                  orgId: orgId,
                  queueId: state.pathParameters['queueId']!,
                  isStaff: true,
                  assignedQueueIds: staff.assignedQueueIds,
                  onBack: () => context.canPop()
                      ? context.pop()
                      : context.go(AppRoutes.staffDesk),
                  unavailableFallback: QueueUnavailableView(
                    onBack: () => context.go(AppRoutes.staffDesk),
                  ),
                );
              },
            ),
          ),
        ],
      ),
      GoRoute(
        path: AppRoutes.staffInviteReceipt,
        redirect: (_, _) => hasInviteReceipt() ? null : AppRoutes.staffDesk,
        onExit: (_, _) {
          ref.read(inviteJoinProvider.notifier).dismissReceipt();
          return true;
        },
        builder: (context, _) => InviteJoinedScreen(
          onContinue: () => context.go(AppRoutes.staffDesk),
        ),
      ),
      StatefulShellRoute.indexedStack(
        builder: (_, _, navigationShell) =>
            AdminShellScaffold(navigationShell: navigationShell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.adminOverview,
                builder: (context, _) => Consumer(
                  builder: (context, widgetRef, _) {
                    final session = widgetRef.watch(sessionStateProvider);
                    final orgId = switch (session) {
                      SessionAdmin(:final profile) => profile.orgId,
                      _ => null,
                    };
                    if (orgId == null) {
                      return const SizedBox.shrink();
                    }
                    return AdminOverviewScreen(
                      orgId: orgId,
                      onOpenSettings: () => context.push(AppRoutes.settings),
                      // `go`, so a double tap cannot stack two screens.
                      onEditVenue: () => context.go(AppRoutes.adminOrgEdit),
                      onOpenQueueDesk: (queueId) =>
                          context.go(AppRoutes.adminQueueDesk(queueId)),
                      onAddQueue: () => context.go(
                        '${AppRoutes.adminQueueNew}?from=overview',
                      ),
                      onManageQueues: () => context.go(AppRoutes.adminQueues),
                      queueRowBuilder: (_, queue, onTap) => QueueOverviewRow(
                        key: ValueKey('overview_queue_${queue.queueId}'),
                        queue: queue,
                        onTap: onTap,
                      ),
                    );
                  },
                ),
                routes: [
                  GoRoute(
                    path: AppRoutes.adminOrgEditPattern,
                    parentNavigatorKey: rootNavigatorKey,
                    builder: (context, _) => Consumer(
                      builder: (context, widgetRef, _) {
                        final session = widgetRef.watch(sessionStateProvider);
                        final orgId = switch (session) {
                          SessionAdmin(:final profile) => profile.orgId,
                          _ => null,
                        };
                        if (orgId == null) {
                          return const SizedBox.shrink();
                        }
                        return EditOrganizationScreen(
                          orgId: orgId,
                          onBack: () => context.canPop()
                              ? context.pop()
                              : context.go(AppRoutes.adminOverview),
                          onSaved: () => context.canPop()
                              ? context.pop()
                              : context.go(AppRoutes.adminOverview),
                          onDeleteOrganization: () =>
                              context.push(AppRoutes.adminOrgDelete),
                        );
                      },
                    ),
                  ),
                  GoRoute(
                    path: AppRoutes.adminOrgDeletePattern,
                    parentNavigatorKey: rootNavigatorKey,
                    builder: (context, _) => Consumer(
                      builder: (context, widgetRef, _) {
                        final session = widgetRef.watch(_routerSessionProvider);
                        final orgId = switch (session) {
                          SessionAdmin(:final profile) => profile.orgId,
                          _ => null,
                        };
                        if (orgId == null) {
                          return const SizedBox.shrink();
                        }
                        final orgData = widgetRef
                            .watch(organizationAndQueuesProvider(orgId))
                            .value;
                        final activeQueues =
                            orgData?.queues
                                .where((q) => !q.archived)
                                .toList() ??
                            const <QueueConfig>[];
                        final liveQueues = <String, OrgDeleteQueueState>{
                          for (final queue in activeQueues)
                            queue.queueId: () {
                              final projAsync = widgetRef.watch(
                                publicQueueProjectionProvider(queue.queueId),
                              );
                              final proj = projAsync.value;
                              return (
                                status: proj?.status ?? queue.status,
                                waitingCount: proj?.waitingTicketIds.length,
                                hasActiveTicket:
                                    proj?.nowServingNumber != null ||
                                    proj?.activeTicketStatus != null,
                                isLoaded: projAsync.hasValue,
                                isLoading: projAsync.isLoading,
                                hasError: projAsync.hasError,
                              );
                            }(),
                        };
                        return DeleteOrganizationScreen(
                          orgId: orgId,
                          liveQueues: liveQueues,
                          onRefreshQueues: () {
                            for (final queue in activeQueues) {
                              widgetRef.invalidate(
                                publicQueueProjectionProvider(queue.queueId),
                              );
                            }
                          },
                          onOpenQueueDesk: (queueId) =>
                              context.go(AppRoutes.adminQueueDesk(queueId)),
                          onClose: () => context.canPop()
                              ? context.pop()
                              : context.go(AppRoutes.adminOverview),
                        );
                      },
                    ),
                  ),
                  GoRoute(
                    path: AppRoutes.adminQueuesPattern,
                    parentNavigatorKey: rootNavigatorKey,
                    builder: (context, _) => Consumer(
                      builder: (context, widgetRef, _) {
                        final session = widgetRef.watch(sessionStateProvider);
                        final orgId = switch (session) {
                          SessionAdmin(:final profile) => profile.orgId,
                          _ => null,
                        };
                        if (orgId == null) {
                          return const SizedBox.shrink();
                        }
                        final orgData = widgetRef
                            .watch(organizationAndQueuesProvider(orgId))
                            .value;
                        final liveStatuses = <String, QueueStatus>{
                          if (orgData != null)
                            for (final queue in orgData.queues)
                              if (!queue.archived)
                                queue.queueId:
                                    widgetRef.watch(
                                      publicQueueProjectionProvider(
                                        queue.queueId,
                                      ).select((state) => state.value?.status),
                                    ) ??
                                    queue.status,
                        };
                        return QueueDirectoryScreen(
                          orgId: orgId,
                          liveStatuses: liveStatuses,
                          onBack: () => context.canPop()
                              ? context.pop()
                              : context.go(AppRoutes.adminOverview),
                          onAddQueue: () => context.go(AppRoutes.adminQueueNew),
                          onEditQueue: (queueId) =>
                              context.go(AppRoutes.adminQueueEdit(queueId)),
                          onOpenCodes: (queueId) =>
                              context.go(AppRoutes.adminQueueCodes(queueId)),
                          onReviewArchive: (queueId) =>
                              context.go(AppRoutes.adminQueueArchive(queueId)),
                          onOpenArchived: (queueId) =>
                              context.go(AppRoutes.adminQueueArchived(queueId)),
                          queueStatusBuilder: (ctx, queue) => Consumer(
                            builder: (ctx, rowRef, _) {
                              final messages = AppLocalizations.of(ctx)!;
                              final format = PaperPassFormat(
                                messages.localeName,
                              );
                              final projection = rowRef.watch(
                                publicQueueProjectionProvider(queue.queueId),
                              );
                              final status =
                                  projection.value?.status ?? queue.status;
                              final waiting =
                                  projection.value?.waitingTicketIds.length;
                              return Wrap(
                                crossAxisAlignment: WrapCrossAlignment.center,
                                spacing: PaperPassMetrics.sm,
                                runSpacing: PaperPassMetrics.xs,
                                children: [
                                  QueueStatusRibbon(status, announce: false),
                                  if (waiting != null)
                                    Text(
                                      messages.adminQueueWaitingCount(
                                        waiting,
                                        format.count(waiting),
                                      ),
                                      style: Theme.of(ctx).textTheme.bodyMedium
                                          ?.copyWith(
                                            color: Theme.of(ctx)
                                                .colorScheme
                                                .onSurfaceVariant,
                                          ),
                                    ),
                                ],
                              );
                            },
                          ),
                        );
                      },
                    ),
                    routes: [
                      GoRoute(
                        path: AppRoutes.adminQueueNewPattern,
                        parentNavigatorKey: rootNavigatorKey,
                        builder: (context, state) {
                          final backRoute =
                              switch (state.uri.queryParameters['from']) {
                                'overview' => AppRoutes.adminOverview,
                                'team' => AppRoutes.adminTeamInvite,
                                _ => AppRoutes.adminQueues,
                              };
                          return Consumer(
                            builder: (context, widgetRef, _) {
                              final session = widgetRef.watch(
                                sessionStateProvider,
                              );
                              final orgId = switch (session) {
                                SessionAdmin(:final profile) => profile.orgId,
                                _ => null,
                              };
                              if (orgId == null) {
                                return const SizedBox.shrink();
                              }
                              return QueueEditorScreen(
                                orgId: orgId,
                                onBack: () => context.go(backRoute),
                                onSaved: () =>
                                    context.go(AppRoutes.adminQueues),
                                onFirstQueueCreated: (queueId) => context.go(
                                  AppRoutes.adminQueueCodes(queueId),
                                ),
                                onLimitRace: () =>
                                    context.go(AppRoutes.adminQueues),
                                unavailableFallback: QueueUnavailableView(
                                  onBack: () =>
                                      context.go(AppRoutes.adminQueues),
                                ),
                              );
                            },
                          );
                        },
                      ),
                      GoRoute(
                        path: AppRoutes.adminQueueCodesPattern,
                        parentNavigatorKey: rootNavigatorKey,
                        builder: (context, state) => Consumer(
                          builder: (context, widgetRef, _) {
                            final session = widgetRef.watch(
                              sessionStateProvider,
                            );
                            final orgId = switch (session) {
                              SessionAdmin(:final profile) => profile.orgId,
                              _ => null,
                            };
                            if (orgId == null) {
                              return const SizedBox.shrink();
                            }
                            return QueueCodesScreen(
                              orgId: orgId,
                              queueId: state.pathParameters['queueId']!,
                              onBack: () => context.canPop()
                                  ? context.pop()
                                  : context.go(AppRoutes.adminQueues),
                              onOpenPoster: () => context.push(
                                AppRoutes.adminQueuePoster(
                                  state.pathParameters['queueId']!,
                                ),
                              ),
                              unavailableFallback: QueueUnavailableView(
                                onBack: () => context.go(AppRoutes.adminQueues),
                              ),
                            );
                          },
                        ),
                      ),
                      GoRoute(
                        path: AppRoutes.adminQueuePosterPattern,
                        parentNavigatorKey: rootNavigatorKey,
                        builder: (context, state) => Consumer(
                          builder: (context, widgetRef, _) {
                            final session = widgetRef.watch(
                              sessionStateProvider,
                            );
                            final orgId = switch (session) {
                              SessionAdmin(:final profile) => profile.orgId,
                              _ => null,
                            };
                            if (orgId == null) {
                              return const SizedBox.shrink();
                            }
                            final queueId = state.pathParameters['queueId']!;
                            return QueuePosterScreen(
                              orgId: orgId,
                              queueId: queueId,
                              isStaff: false,
                              onBack: () => context.canPop()
                                  ? context.pop()
                                  : context.go(
                                      AppRoutes.adminQueueCodes(queueId),
                                    ),
                              onOpenCodes: () => context.go(
                                AppRoutes.adminQueueCodes(queueId),
                              ),
                              unavailableFallback: QueueUnavailableView(
                                onBack: () => context.go(AppRoutes.adminQueues),
                              ),
                            );
                          },
                        ),
                      ),
                      GoRoute(
                        path: AppRoutes.adminQueueEditPattern,
                        parentNavigatorKey: rootNavigatorKey,
                        builder: (context, state) => Consumer(
                          builder: (context, widgetRef, _) {
                            final session = widgetRef.watch(
                              sessionStateProvider,
                            );
                            final orgId = switch (session) {
                              SessionAdmin(:final profile) => profile.orgId,
                              _ => null,
                            };
                            if (orgId == null) {
                              return const SizedBox.shrink();
                            }
                            return QueueEditorScreen(
                              orgId: orgId,
                              queueId: state.pathParameters['queueId']!,
                              onBack: () => context.go(AppRoutes.adminQueues),
                              onSaved: () => context.go(AppRoutes.adminQueues),
                              onOpenArchive: (queueId) => context.go(
                                AppRoutes.adminQueueArchive(queueId),
                              ),
                              onLimitRace: () =>
                                  context.go(AppRoutes.adminQueues),
                              unavailableFallback: QueueUnavailableView(
                                onBack: () => context.go(AppRoutes.adminQueues),
                              ),
                              countedTicketsBuilder: (ctx, queueId, builder) =>
                                  Consumer(
                                    builder: (ctx, countRef, _) {
                                      final projection = countRef.watch(
                                        publicQueueProjectionProvider(queueId),
                                      );
                                      return builder(
                                        ctx,
                                        projection.value?.countedSessionTickets,
                                      );
                                    },
                                  ),
                            );
                          },
                        ),
                      ),
                      GoRoute(
                        path: AppRoutes.adminQueueArchivePattern,
                        parentNavigatorKey: rootNavigatorKey,
                        builder: (context, state) => Consumer(
                          builder: (context, widgetRef, _) {
                            final session = widgetRef.watch(
                              sessionStateProvider,
                            );
                            final orgId = switch (session) {
                              SessionAdmin(:final profile) => profile.orgId,
                              _ => null,
                            };
                            if (orgId == null) {
                              return const SizedBox.shrink();
                            }
                            return QueueArchiveScreen(
                              orgId: orgId,
                              queueId: state.pathParameters['queueId']!,
                              onBack: () => context.canPop()
                                  ? context.pop()
                                  : context.go(AppRoutes.adminQueues),
                              onArchived: () =>
                                  context.go(AppRoutes.adminQueues),
                              unavailableFallback: QueueUnavailableView(
                                onBack: () => context.go(AppRoutes.adminQueues),
                              ),
                            );
                          },
                        ),
                      ),
                      GoRoute(
                        path: AppRoutes.adminQueueArchivedPattern,
                        parentNavigatorKey: rootNavigatorKey,
                        builder: (context, state) => Consumer(
                          builder: (context, widgetRef, _) {
                            final session = widgetRef.watch(
                              sessionStateProvider,
                            );
                            final orgId = switch (session) {
                              SessionAdmin(:final profile) => profile.orgId,
                              _ => null,
                            };
                            if (orgId == null) {
                              return const SizedBox.shrink();
                            }
                            return QueueArchivedScreen(
                              orgId: orgId,
                              queueId: state.pathParameters['queueId']!,
                              onBack: () => context.canPop()
                                  ? context.pop()
                                  : context.go(AppRoutes.adminQueues),
                              unavailableFallback: QueueUnavailableView(
                                onBack: () => context.go(AppRoutes.adminQueues),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                  GoRoute(
                    path: AppRoutes.adminQueueDeskPattern,
                    parentNavigatorKey: rootNavigatorKey,
                    builder: (context, state) => Consumer(
                      builder: (context, widgetRef, _) {
                        final session = widgetRef.watch(sessionStateProvider);
                        final orgId = switch (session) {
                          SessionAdmin(:final profile) => profile.orgId,
                          _ => null,
                        };
                        return AdminQueueDeskScreen(
                          orgId: orgId,
                          queueId: state.pathParameters['queueId']!,
                          onBack: () => context.canPop()
                              ? context.pop()
                              : context.go(AppRoutes.adminOverview),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.adminTeam,
                builder: (context, _) => Consumer(
                  builder: (context, widgetRef, _) {
                    final session = widgetRef.watch(sessionStateProvider);
                    final orgId = switch (session) {
                      SessionAdmin(:final profile) => profile.orgId,
                      _ => null,
                    };
                    if (orgId == null) {
                      return const SizedBox.shrink();
                    }
                    return TeamScreen(
                      orgId: orgId,
                      onOpenSettings: () => context.push(AppRoutes.settings),
                      onInviteStaff: () =>
                          context.go(AppRoutes.adminTeamInvite),
                    );
                  },
                ),
                routes: [
                  GoRoute(
                    path: AppRoutes.adminTeamInvitePattern,
                    parentNavigatorKey: rootNavigatorKey,
                    builder: (context, _) => Consumer(
                      builder: (context, widgetRef, _) {
                        final session = widgetRef.watch(sessionStateProvider);
                        final orgId = switch (session) {
                          SessionAdmin(:final profile) => profile.orgId,
                          _ => null,
                        };
                        if (orgId == null) {
                          return const SizedBox.shrink();
                        }
                        return InviteStaffScreen(
                          orgId: orgId,
                          onBack: () => context.canPop()
                              ? context.pop()
                              : context.go(AppRoutes.adminTeam),
                          onCreateQueue: () => context.go(
                            '${AppRoutes.adminQueueNew}?from=team',
                          ),
                          onDone: () => context.go(AppRoutes.adminTeam),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.adminAnalytics,
                builder: (context, _) => Consumer(
                  builder: (context, widgetRef, _) {
                    final session = widgetRef.watch(sessionStateProvider);
                    final orgId = switch (session) {
                      SessionAdmin(:final profile) => profile.orgId,
                      _ => null,
                    };
                    if (orgId == null) {
                      return const SizedBox.shrink();
                    }
                    return AdminAnalyticsScreen(
                      orgId: orgId,
                      onOpenSettings: () => context.push(AppRoutes.settings),
                    );
                  },
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.adminReviews,
                builder: (context, _) => Consumer(
                  builder: (context, widgetRef, _) {
                    final session = widgetRef.watch(sessionStateProvider);
                    final orgId = switch (session) {
                      SessionAdmin(:final profile) => profile.orgId,
                      _ => null,
                    };
                    if (orgId == null) {
                      return const SizedBox.shrink();
                    }
                    return AdminReviewsScreen(
                      orgId: orgId,
                      onOpenSettings: () => context.push(AppRoutes.settings),
                    );
                  },
                ),
              ),
            ],
          ),
        ],
      ),
    ],
  );

  ref.onDispose(() {
    router.dispose();
    refreshNotifier.dispose();
  });

  return router;
});

final class _RouterRefreshNotifier extends ChangeNotifier {
  void refresh() => notifyListeners();
}
