// Persisted locale selection (task 5.1 / design D6): the drawer toggle
// flips the app between English and Spanish; the choice persists in
// shared_preferences and is restored on the next launch.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_i18n.dart';

const localeStorageKey = 'locale';

abstract class LocaleStorage {
  Future<AppLocale?> read();
  Future<void> write(AppLocale locale);
}

class SharedPreferencesLocaleStorage implements LocaleStorage {
  final SharedPreferences _prefs;

  SharedPreferencesLocaleStorage(this._prefs);

  @override
  Future<AppLocale?> read() async =>
      AppLocaleX.fromStorageName(_prefs.getString(localeStorageKey));

  @override
  Future<void> write(AppLocale locale) =>
      _prefs.setString(localeStorageKey, locale.storageName);
}

/// In-memory replacement for tests.
class InMemoryLocaleStorage implements LocaleStorage {
  AppLocale? stored;

  @override
  Future<AppLocale?> read() => Future.value(stored);

  @override
  Future<void> write(AppLocale locale) async {
    stored = locale;
  }
}

/// Overridden at bootstrap with the pre-loaded locale.
final initialLocaleProvider = Provider<AppLocale>((ref) => AppLocale.en);

/// Overridden at bootstrap with the real store; tests substitute
/// [InMemoryLocaleStorage].
final localeStorageProvider = Provider<LocaleStorage>(
  (ref) => throw UnimplementedError(
      'localeStorageProvider must be overridden at bootstrap'),
);

final localeProvider =
    NotifierProvider<LocaleNotifier, AppLocale>(LocaleNotifier.new);

class LocaleNotifier extends Notifier<AppLocale> {
  @override
  AppLocale build() => ref.watch(initialLocaleProvider);

  Future<void> setLocale(AppLocale locale) async {
    if (state != locale) {
      state = locale;
      await ref.read(localeStorageProvider).write(locale);
    }
  }

  /// Drawer toggle: switch to the other language and persist.
  Future<void> toggle() => setLocale(state.next);
}
