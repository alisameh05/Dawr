import 'package:dawr/core/core.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/settings/settings.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:dawr/routing/role_shells.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Optional initial route override used by app-seam deep-link tests.
final initialRouteProvider = Provider<String>((ref) => AppRoutes.launch);

/// Application `go_router` enforcing locked role-separated shells and live
/// re-routing on Auth and API-22 profile/membership changes (SPEC-3.1.4).
final appRouterProvider = Provider<GoRouter>((ref) {
  final rootNavigatorKey = GlobalKey<NavigatorState>(debugLabel: 'root');
  final refreshNotifier = _RouterRefreshNotifier();
  ref.listen<SessionState>(sessionStateProvider, (_, _) {
    refreshNotifier.refresh();
  });

  final router = GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: ref.read(initialRouteProvider),
    refreshListenable: refreshNotifier,
    redirect: (_, state) => resolveRoleRedirect(
      session: ref.read(sessionStateProvider),
      location: state.uri.path,
    ),
    routes: [
      GoRoute(
        path: AppRoutes.launch,
        builder: (_, _) => const LaunchScreen(reserveSettingsSpace: true),
      ),
      GoRoute(
        path: AppRoutes.welcome,
        builder: (context, _) => WelcomeScreen(
          onOpenSettings: () => context.push(AppRoutes.settings),
        ),
      ),
      GoRoute(
        path: AppRoutes.roleSelection,
        builder: (context, _) => RoleSelectionScreen(
          onOpenSettings: () => context.push(AppRoutes.settings),
        ),
      ),
      GoRoute(
        path: AppRoutes.providerOnboarding,
        builder: (context, _) => ProviderOnboardingScreen(
          onOpenSettings: () => context.push(AppRoutes.settings),
        ),
      ),
      GoRoute(
        path: AppRoutes.settings,
        parentNavigatorKey: rootNavigatorKey,
        builder: (_, _) => const SettingsScreen(),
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
                    onOpenSettings: () => context.push(AppRoutes.settings),
                    onOpenDetail: () => context.push(AppRoutes.customerDetail),
                  );
                },
                routes: [
                  GoRoute(
                    path: 'detail',
                    parentNavigatorKey: rootNavigatorKey,
                    builder: (_, _) => const DetailPlaceholderScreen(
                      fallbackRoute: AppRoutes.customerHome,
                    ),
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.customerHistory,
                builder: (context, _) {
                  final messages = AppLocalizations.of(context)!;
                  return RoleTabPlaceholderScreen(
                    title: messages.navCustomerHistory,
                    body: messages.customerHistoryPlaceholder,
                    onOpenSettings: () => context.push(AppRoutes.settings),
                  );
                },
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.customerAccount,
                builder: (context, _) {
                  final messages = AppLocalizations.of(context)!;
                  return RoleTabPlaceholderScreen(
                    title: messages.navCustomerAccount,
                    body: messages.customerAccountPlaceholder,
                    onOpenSettings: () => context.push(AppRoutes.settings),
                    showSignOut: true,
                  );
                },
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: AppRoutes.staffDesk,
        builder: (context, _) => StaffDeskScreen(
          onOpenSettings: () => context.push(AppRoutes.settings),
          onOpenDetail: () => context.push(AppRoutes.staffDetail),
        ),
        routes: [
          GoRoute(
            path: 'detail',
            parentNavigatorKey: rootNavigatorKey,
            builder: (_, _) => const DetailPlaceholderScreen(
              fallbackRoute: AppRoutes.staffDesk,
            ),
          ),
        ],
      ),
      StatefulShellRoute.indexedStack(
        builder: (_, _, navigationShell) =>
            AdminShellScaffold(navigationShell: navigationShell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.adminOverview,
                builder: (context, _) {
                  final messages = AppLocalizations.of(context)!;
                  return RoleTabPlaceholderScreen(
                    title: messages.navAdminOverview,
                    body: messages.adminOverviewPlaceholder,
                    onOpenSettings: () => context.push(AppRoutes.settings),
                    onOpenDetail: () => context.push(AppRoutes.adminDetail),
                    showSignOut: true,
                  );
                },
                routes: [
                  GoRoute(
                    path: 'detail',
                    parentNavigatorKey: rootNavigatorKey,
                    builder: (_, _) => const DetailPlaceholderScreen(
                      fallbackRoute: AppRoutes.adminOverview,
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
                builder: (context, _) {
                  final messages = AppLocalizations.of(context)!;
                  return RoleTabPlaceholderScreen(
                    title: messages.navAdminTeam,
                    body: messages.adminTeamPlaceholder,
                    onOpenSettings: () => context.push(AppRoutes.settings),
                  );
                },
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.adminAnalytics,
                builder: (context, _) {
                  final messages = AppLocalizations.of(context)!;
                  return RoleTabPlaceholderScreen(
                    title: messages.navAdminAnalytics,
                    body: messages.adminAnalyticsPlaceholder,
                    onOpenSettings: () => context.push(AppRoutes.settings),
                  );
                },
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.adminReviews,
                builder: (context, _) {
                  final messages = AppLocalizations.of(context)!;
                  return RoleTabPlaceholderScreen(
                    title: messages.navAdminReviews,
                    body: messages.adminReviewsPlaceholder,
                    onOpenSettings: () => context.push(AppRoutes.settings),
                  );
                },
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
