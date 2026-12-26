import 'package:bussola/services/app_updates.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('AndroidRelease parses version code, APK asset and manual flag', () {
    final release = AndroidRelease.parse({
      'tag_name': 'v1.1.0+7',
      'body': 'Bugfix\nversion_code: 7\nmanual_migration_needed: true',
      'assets': [
        {
          'browser_download_url': 'https://github.com/samuele-brusegan/bussola-flutter/releases/download/v1.1.0%2B7/app-store-release.apk',
        },
        {
          'browser_download_url': 'https://github.com/samuele-brusegan/bussola-flutter/releases/download/v1.1.0%2B7/bussola.apk',
        },
      ],
    });
    expect(release, isNotNull);
    expect(release!.code, 7);
    expect(release.manual, isTrue);
    expect(release.apk!.path, endsWith('/bussola.apk'));
  });

  test('AndroidRelease ignores drafts, prereleases and malformed rows', () {
    final row = {
      'tag_name': 'v1.1.0+7',
      'body': 'version_code: 7',
      'assets': const [],
    };
    expect(AndroidRelease.parse({...row, 'draft': true}), isNull);
    expect(AndroidRelease.parse({...row, 'prerelease': true}), isNull);
    expect(AndroidRelease.parse({'tag_name': 'v1.1.0', 'body': ''}), isNull);
  });

  test('AndroidUpdatePlan keeps Play updates without GitHub metadata', () {
    final plan = AndroidUpdatePlan.select(const [], 4, 8);
    expect(plan, isNotNull);
    expect(plan!.code, 8);
    expect(plan.version, 'build 8');
    expect(plan.manual, isFalse);
  });

  test('AndroidUpdatePlan detects intermediate manual migrations', () {
    release(int code, bool manual) => AndroidRelease(
      code,
      'v1.0.$code',
      manual,
      Uri.https(
        'github.com',
        '/samuele-brusegan/bussola-flutter/releases/download/v$code/bussola.apk',
      ),
    );
    final plan = AndroidUpdatePlan.select(
      [release(8, false), release(6, true), release(5, false)],
      4,
      null,
    );
    expect(plan!.code, 8);
    expect(plan.version, 'v1.0.8');
    expect(plan.manual, isTrue);
    expect(plan.apk!.path, endsWith('/bussola.apk'));
    expect(
      AndroidUpdatePlan.select(
        [release(6, true), release(8, false)],
        6,
        null,
      )!.manual,
      isFalse,
    );
  });

  test('AndroidUpdatePlan does not bypass a lower Play target', () {
    release(int code) => AndroidRelease(code, 'v$code', false, null);
    final plan = AndroidUpdatePlan.select([release(9)], 4, 7);
    expect(plan!.code, 7);
    expect(plan.version, 'build 7');
  });

  test(
    'AndroidRelease accepts version code from tag and rejects foreign assets',
    () {
      final release = AndroidRelease.parse({
        'tag_name': 'v1.1.0+8',
        'body': 'manual_migration_needed=false',
        'assets': [
          {'browser_download_url': 'https://evil.example/bussola.apk'},
        ],
      });
      expect(release, isNotNull);
      expect(release!.code, 8);
      expect(release.manual, isFalse);
      expect(release.apk, isNull);
    },
  );
}
