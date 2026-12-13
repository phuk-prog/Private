import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:url_launcher/url_launcher.dart';

import 'app/accessibility_preferences.dart';
import 'app/app_destination.dart';
import 'app/async_action_guard.dart';
import 'app/balance_policies.dart';
import 'app/calendar_policies.dart';
import 'app/region_change_policy.dart';
import 'app/route_policy.dart';
import 'app/app_metadata.dart';
import 'backup_service.dart';
import 'database.dart';
import 'engine.dart';
import 'excel_importer.dart';
import 'finance/financial_input.dart';
import 'finance/money_display.dart';
import 'features/settings/settings_search_catalog.dart';
import 'features/settings/settings_health.dart';
import 'layout_designs.dart';
import 'models.dart';
import 'onboarding.dart';
import 'secure_auth.dart';
import 'security.dart';
import 'services/apk_update_verifier.dart';
import 'services/app_lock_controller.dart';
import 'services/banking_lifecycle.dart';
import 'services/local_diagnostics.dart';
import 'services/screen_privacy.dart';

part 'app/bootstrap.dart';
part 'app/app_shell.dart';
part 'app/home.dart';
part 'features/calendar/calendar_tab.dart';
part 'features/calendar/calendar_grid.dart';
part 'features/calendar/calendar_forecast_view.dart';
part 'features/calendar/calendar_activity.dart';
part 'features/calendar/calendar_forecast.dart';
part 'features/recurring/recurring_tab.dart';
part 'features/balance/balance_tab.dart';
part 'features/debts/debts_tab.dart';
part 'features/settings/settings_tab.dart';
part 'features/settings/settings_information.dart';
part 'features/settings/settings_data.dart';
part 'features/settings/settings_backup.dart';
part 'features/settings/settings_planning.dart';
part 'features/settings/settings_security.dart';
part 'features/settings/settings_appearance.dart';
part 'features/settings/settings_connections_updates.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  LocalDiagnostics.install();
  runApp(const MoneyCalendarBootstrap());
}

String _currencySymbol = '£';
String _displayDateFormat = 'DD/MM/YYYY';
