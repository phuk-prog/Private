import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:open_filex/open_filex.dart';
import 'package:url_launcher/url_launcher.dart';

import 'app/accessibility_preferences.dart';
import 'app/app_destination.dart';
import 'app/async_action_guard.dart';
import 'app/balance_policies.dart';
import 'app/calendar_policies.dart';
import 'app/category_colours.dart';
import 'app/region_change_policy.dart';
import 'app/route_policy.dart';
import 'app/app_metadata.dart';
import 'backup_service.dart';
import 'database.dart';
import 'engine.dart';
import 'excel_importer.dart';
import 'finance/account_outlook.dart';
import 'finance/bill_list.dart';
import 'finance/budgets.dart';
import 'finance/duplicate_finder.dart';
import 'finance/plans.dart';
import 'finance/reminders.dart';
import 'finance/spending.dart';
import 'finance/financial_input.dart';
import 'finance/home_widgets.dart';
import 'finance/money_display.dart';
import 'finance/payment_icons.dart';
import 'layout_designs.dart';
import 'models.dart';
import 'onboarding.dart';
import 'secure_auth.dart';
import 'security.dart';
import 'services/apk_update_verifier.dart';
import 'services/app_lock_controller.dart';
import 'services/banking_lifecycle.dart';
import 'services/local_diagnostics.dart';
import 'services/phone_link.dart';
import 'services/screen_privacy.dart';

part 'app/bootstrap.dart';
part 'app/app_shell.dart';
part 'app/home.dart';
part 'features/shared/page_kit.dart';
part 'features/shared/payment_labels.dart';
part 'features/shared/icon_picker.dart';
part 'features/blocks/blocks_common.dart';
part 'features/blocks/blocks_accounts.dart';
part 'features/blocks/blocks_calendar.dart';
part 'features/blocks/blocks_forecast.dart';
part 'features/home/home_tab.dart';
part 'features/home/safe_page.dart';
part 'features/more/duplicates_page.dart';
part 'features/settings/settings_reminders.dart';
part 'features/blocks/blocks_recurring.dart';
part 'features/blocks/blocks_debts.dart';
part 'features/calendar/calendar_tab.dart';
part 'features/calendar/calendar_events.dart';
part 'features/calendar/payment_actions.dart';
part 'features/calendar/one_off_form.dart';
part 'features/recurring/recurring_tab.dart';
part 'features/recurring/recurring_form.dart';
part 'features/accounts/accounts_tab.dart';
part 'features/accounts/account_form.dart';
part 'features/accounts/account_page.dart';
part 'features/accounts/differences_page.dart';
part 'features/accounts/balances_page.dart';
part 'features/accounts/past_balances.dart';
part 'features/debts/debts_tab.dart';
part 'features/debts/debt_page.dart';
part 'features/debts/debt_forms.dart';
part 'features/activity/activity_page.dart';
part 'features/more/more_tab.dart';
part 'features/more/budgets_page.dart';
part 'features/more/goals_page.dart';
part 'features/more/plans_page.dart';
part 'features/more/help_page.dart';
part 'features/more/widgets_page.dart';
part 'features/settings/settings_page.dart';
part 'features/settings/settings_appearance.dart';
part 'features/settings/settings_connections_updates.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  LocalDiagnostics.install();
  LicenseRegistry.addLicense(() async* {
    for (final font in const ['BricolageGrotesque', 'Figtree']) {
      yield LicenseEntryWithLineBreaks([
        font,
      ], await rootBundle.loadString('assets/fonts/$font-OFL.txt'));
    }
  });
  runApp(const MoneyCalendarBootstrap());
}

String _currencySymbol = '£';
String _displayDateFormat = 'DD/MM/YYYY';
