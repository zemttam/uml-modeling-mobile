// Tests for the localized strings and the persisted LocaleNotifier
// (task 5.1): switching locale changes resolved strings and the choice
// persists through the storage layer.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/i18n/app_i18n.dart';
import 'package:mobile/i18n/locale_provider.dart';

void main() {
  test('en and es dictionaries define exactly the same keys', () {
    expect(en.keys.toSet(), equals(es.keys.toSet()));
    expect(en.keys, isNot(contains(null)));
  });

  group('resolved strings', () {
    test('English resolves auth and app strings', () {
      expect(AppLocale.en.t('auth.loginTitle'), 'Log in');
      expect(AppLocale.en.t('app.projectsCreated'), 'Projects created');
      expect(AppLocale.en.t('language.current'), 'English');
    });

    test('Spanish resolves the mirrored keys', () {
      expect(AppLocale.es.t('auth.loginTitle'), 'Iniciar sesión');
      expect(AppLocale.es.t('app.projectsCreated'), 'Proyectos creados');
      expect(AppLocale.es.t('language.current'), 'Español');
    });

    test('interpolation slots resolve', () {
      expect(
        AppLocale.en.t('app.welcomeTitle', params: {'username': 'ana'}),
        'Welcome ana',
      );
      expect(
        AppLocale.en.t('app.connectedCount', params: {'n': '3'}),
        '3 connected',
      );
      expect(
        AppLocale.es.t('app.connectedCount', params: {'n': '3'}),
        '3 conectados',
      );
    });

    test('unknown keys surface the key itself', () {
      expect(AppLocale.en.t('no.such.key'), 'no.such.key');
    });
  });

  group('LocaleNotifier persistence', () {
    late InMemoryLocaleStorage storage;

    ProviderContainer container(AppLocale initial) => ProviderContainer(
          overrides: [
            initialLocaleProvider.overrideWithValue(initial),
            localeStorageProvider.overrideWithValue(storage),
          ],
        );

    setUp(() {
      storage = InMemoryLocaleStorage();
    });

    test('toggling switches the resolved strings', () async {
      final c = container(AppLocale.en);
      addTearDown(c.dispose);
      expect(c.read(localeProvider), AppLocale.en);
      await c.read(localeProvider.notifier).toggle();
      expect(c.read(localeProvider), AppLocale.es);
    });

    test('toggling persists the choice', () async {
      final c = container(AppLocale.en);
      addTearDown(c.dispose);
      await c.read(localeProvider.notifier).toggle();
      expect(storage.stored, AppLocale.es);
    });

    test('setting the same locale twice does not re-persist', () async {
      final c = container(AppLocale.es);
      addTearDown(c.dispose);
      await c.read(localeProvider.notifier).setLocale(AppLocale.es);
      expect(storage.stored, isNull,
          reason: 'no write for an unchanged locale');
    });

    test('next cycles between the two supported languages', () {
      expect(AppLocale.en.next, AppLocale.es);
      expect(AppLocale.es.next, AppLocale.en);
    });
  });
}
