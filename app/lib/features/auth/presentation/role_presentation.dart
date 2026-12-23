import 'package:dawr/features/auth/domain/auth_models.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';

/// How each account type looks and reads wherever it is offered or shown.
extension AccountRolePresentation on AccountRole {
  IconData get icon => switch (this) {
    AccountRole.customer => Icons.confirmation_number_outlined,
    AccountRole.serviceProvider => Icons.storefront_outlined,
  };

  String label(AppLocalizations messages) => switch (this) {
    AccountRole.customer => messages.roleCustomerLabel,
    AccountRole.serviceProvider => messages.roleProviderLabel,
  };

  String description(AppLocalizations messages) => switch (this) {
    AccountRole.customer => messages.roleCustomerBody,
    AccountRole.serviceProvider => messages.roleProviderBody,
  };
}
