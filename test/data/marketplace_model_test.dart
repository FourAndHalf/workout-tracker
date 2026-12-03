import 'dart:convert';

import 'package:fitness_tracker/data/models/marketplace_model.dart';
import 'package:fitness_tracker/data/models/program_model.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Marketplace enums', () {
    test('MarketplaceSort wire values and fallback', () {
      expect(MarketplaceSort.fromWire('popular'), MarketplaceSort.popular);
      expect(MarketplaceSort.fromWire('newest'), MarketplaceSort.newest);
      expect(MarketplaceSort.fromWire('unknown'), MarketplaceSort.popular);
      expect(MarketplaceSort.popular.wireValue, 'popular');
      expect(MarketplaceSort.newest.wireValue, 'newest');
    });

    test('MarketplaceTrackStatus wire values and fallback', () {
      expect(
        MarketplaceTrackStatus.fromWire('published'),
        MarketplaceTrackStatus.published,
      );
      expect(
        MarketplaceTrackStatus.fromWire('hidden'),
        MarketplaceTrackStatus.hidden,
      );
      expect(
        MarketplaceTrackStatus.fromWire('removed'),
        MarketplaceTrackStatus.removed,
      );
      expect(
        MarketplaceTrackStatus.fromWire(null),
        MarketplaceTrackStatus.published,
      );
    });

    test('MarketplaceReportReason wire values and fallback', () {
      for (final reason in MarketplaceReportReason.values) {
        expect(MarketplaceReportReason.fromWire(reason.wireValue), reason);
        expect(reason.label, isNotEmpty);
      }
      expect(
        MarketplaceReportReason.fromWire('bogus'),
        MarketplaceReportReason.other,
      );
    });
  });

  group('MarketplaceTrack & Version defensive parsing', () {
    test('handles numeric doubles, missing optionals, and tag limits', () {
      final json = {
        'id': 'track-1',
        'author_id': 'user-1',
        'author_display_name': 'Alex',
        'title': 'Upper / Lower Strength',
        'description': '4-day progression',
        'track_kind': 'split',
        'is_repeating_split': true,
        'setting': 'gym',
        'level': 'Intermediate',
        'days_per_week': 4.0,
        'duration_weeks': 1.0,
        'tags': [
          'hypertrophy',
          'strength',
          '',
          'upper-lower',
          't4',
          't5',
          't6',
          't7',
          't8',
          't9',
          't10',
          't11',
        ],
        'latest_version': 3.0,
        'import_count': 42.0,
        'report_count': 1.0,
        'status': 'published',
        'created_at': '2026-11-01T10:00:00Z',
        'updated_at': '2026-11-05T12:00:00Z',
      };

      final track = MarketplaceTrack.fromJson(json);
      expect(track.id, 'track-1');
      expect(track.isSplit, isTrue);
      expect(track.isPublished, isTrue);
      expect(track.daysPerWeek, 4);
      expect(track.durationWeeks, 1);
      expect(track.latestVersion, 3);
      expect(track.importCount, 42);
      expect(track.reportCount, 1);
      expect(track.tags, hasLength(10));
      expect(track.tags.contains('t11'), isFalse);

      final roundTrip = MarketplaceTrack.fromJson(track.toJson());
      expect(roundTrip.title, track.title);
      expect(roundTrip.latestVersion, 3);
      expect(roundTrip.importCount, 42);
    });

    test('MarketplaceTrackVersion handles payload_json as Map or JSON String', () {
      final payload = {
        'programId': 'p1',
        'programName': 'Test',
        'weeks': [
          {
            'number': 1,
            'id': 'w1',
            'title': 'Week 1',
            'days': [],
          },
        ],
      };

      final fromMap = MarketplaceTrackVersion.fromJson({
        'id': 'v1',
        'track_id': 't1',
        'version': 2.0,
        'changelog': 'Added progression',
        'payload_json': payload,
        'exercise_count': 12.0,
        'created_at': '2026-11-02T08:30:00Z',
      });
      expect(fromMap.version, 2);
      expect(fromMap.exerciseCount, 12);
      expect(fromMap.payloadJson['programName'], 'Test');

      final fromStr = MarketplaceTrackVersion.fromJson({
        'id': 'v1',
        'track_id': 't1',
        'version': 2,
        'payload_json': jsonEncode(payload),
        'exercise_count': 12,
        'created_at': 'invalid-date',
      });
      expect(fromStr.payloadJson['programName'], 'Test');
      expect(fromStr.createdAt.millisecondsSinceEpoch, 0);
    });

    test('MarketplaceTrackDetail round-trips via toJson/fromJson', () {
      final created = DateTime.utc(2026, 11, 1);
      final track = MarketplaceTrack(
        id: 't1',
        authorId: 'a1',
        authorDisplayName: 'Sam',
        title: 'Push Pull Legs',
        createdAt: created,
        updatedAt: created,
      );
      final v1 = MarketplaceTrackVersion(
        id: 'v1',
        trackId: 't1',
        version: 1,
        payloadJson: const {'programName': 'Push Pull Legs', 'weeks': []},
        exerciseCount: 15,
        createdAt: created,
      );
      final detail = MarketplaceTrackDetail(
        track: track,
        latestVersion: v1,
        versions: [v1],
      );

      final parsed = MarketplaceTrackDetail.fromJson(detail.toJson());
      expect(parsed.track.id, 't1');
      expect(parsed.latestVersion.version, 1);
      expect(parsed.versions, hasLength(1));
    });
  });

  group('MarketplaceQuery & metadata helpers', () {
    test('MarketplaceQuery copyWith, hasActiveFilters, and cacheKey', () {
      const base = MarketplaceQuery();
      expect(base.hasActiveFilters, isFalse);

      final filtered = base.copyWith(
        search: 'Upper',
        setting: 'gym',
        daysPerWeek: 4,
      );
      expect(filtered.hasActiveFilters, isTrue);
      expect(filtered.cacheKey, isNot(equals(base.cacheKey)));

      final cleared = filtered.copyWith(
        search: '',
        clearSetting: true,
        clearDaysPerWeek: true,
      );
      expect(cleared.hasActiveFilters, isFalse);
      expect(cleared.cacheKey, base.cacheKey);
    });

    test('normalizeMarketplaceSetting, normalizeMarketplaceLevel, countTrackExercises', () {
      expect(normalizeMarketplaceSetting(' GYM '), 'gym');
      expect(normalizeMarketplaceSetting('Home'), 'home');
      expect(normalizeMarketplaceSetting('Both'), 'both');
      expect(normalizeMarketplaceSetting('outdoor'), isNull);

      expect(normalizeMarketplaceLevel('beginner'), 'Beginner');
      expect(normalizeMarketplaceLevel('INTERMEDIATE'), 'Intermediate');
      expect(normalizeMarketplaceLevel('advanced'), 'Advanced');
      expect(normalizeMarketplaceLevel('elite'), isNull);

      final track = ProgramModel(
        schemaVersion: 1,
        programId: 'c1',
        programName: 'Custom',
        weeks: [
          WeekModel(
            number: 1,
            id: 'w1',
            title: 'W1',
            days: [
              DayModel(
                id: 'd1',
                name: 'D1',
                order: 1,
                blocks: [
                  BlockModel(
                    id: 'b1',
                    name: 'B1',
                    type: 'straight',
                    targetSets: 3,
                    exercises: [
                      ExerciseModel(
                        id: 'e1',
                        order: 1,
                        name: 'Squat',
                        targetSets: 3,
                        logMode: 'weightReps',
                      ),
                      ExerciseModel(
                        id: 'e2',
                        order: 2,
                        name: 'Plank',
                        targetSets: 2,
                        logMode: 'time',
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ],
      );
      expect(countTrackExercises(track), 2);
    });
  });
}
