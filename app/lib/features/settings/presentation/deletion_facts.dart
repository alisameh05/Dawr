import 'package:dawr/core/core.dart';
import 'package:dawr/core/domain/organization_models.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/customer_ticket/customer_ticket.dart';
import 'package:dawr/features/organization/organization.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// What deleting the signed-in account changes for others.
sealed class DeletionFacts {
  const DeletionFacts();
}

/// A Customer loses these Waiting and Called Tickets.
final class CustomerDeletionFacts extends DeletionFacts {
  const CustomerDeletionFacts(this.canceledTickets);

  final List<Ticket> canceledTickets;
}

/// The venue a Staff member leaves or an Admin owns.
final class MemberDeletionFacts extends DeletionFacts {
  const MemberDeletionFacts(this.venue);

  final BilingualName venue;
}

/// A Service Provider without an Organization affects nobody.
final class ProviderDeletionFacts extends DeletionFacts {
  const ProviderDeletionFacts();
}

final deletionFactsProvider = Provider.autoDispose<AsyncValue<DeletionFacts>>((
  ref,
) {
  final session = ref.watch(sessionStateProvider);
  switch (session) {
    case SessionCustomer():
      final repository = ref.watch(customerTicketRepositoryProvider);
      if (repository == null) return const AsyncLoading();
      final tickets = ref.watch(activeTicketsProvider(repository));
      // An empty device cache doesn't show that there are none.
      if (tickets case AsyncData(value: final saved)
          when saved.isFromCache && saved.data.isEmpty) {
        return const AsyncLoading();
      }
      return tickets.whenData(
        (snapshot) => CustomerDeletionFacts([
          for (final ticket in snapshot.data)
            if (ticket.status != TicketStatus.serving) ticket,
        ]),
      );
    case SessionStaff(:final profile) || SessionAdmin(:final profile):
      return ref
          .watch(organizationAndQueuesProvider(profile.orgId!))
          .whenData(_venue);
    case SessionProviderNeedsOrg() || SessionProviderUnverified():
      return const AsyncData(ProviderDeletionFacts());
    case SessionLoading() ||
        SessionSignedOut() ||
        SessionCheckFailed() ||
        SessionNeedsRole():
      return const AsyncLoading();
  }
});

DeletionFacts _venue(OrganizationAndQueues read) => MemberDeletionFacts(
  BilingualName(
    arabic: read.organization.nameAr,
    english: read.organization.nameEn,
  ),
);

/// Reads the facts again after a failure.
void retryDeletionFacts(WidgetRef ref) {
  if (ref.read(customerTicketRepositoryProvider) case final repository?) {
    ref.invalidate(activeTicketsProvider(repository));
  }
  final profile = ref.read(sessionStateProvider).profile;
  if (profile?.orgId case final orgId?) {
    ref.invalidate(organizationAndQueuesProvider(orgId));
  }
}
