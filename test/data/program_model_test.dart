import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fitness_tracker/data/models/library_model.dart';
import 'package:fitness_tracker/data/models/program_model.dart';
import 'package:fitness_tracker/data/repositories/program_repository.dart';

void main() {
  group('ProgramModel Deserialization Tests', () {
    test('Parses program_full.json correctly', () {
      final file = File('assets/programs/program_full.json');
      expect(
        file.existsSync(),
        isTrue,
        reason: 'assets/programs/program_full.json must exist',
      );

      final jsonString = file.readAsStringSync();
      final Map<String, dynamic> jsonMap = jsonDecode(jsonString);

      final program = ProgramModel.fromJson(jsonMap);

      expect(program.programId, equals('ffts-4week'));
      expect(program.programName, equals('Strength & Hypertrophy'));
      expect(program.weeks.length, equals(4));

      final week1 = program.weeks.first;
      expect(week1.number, equals(1));
      expect(week1.title, equals('Fucked From The Start'));
      expect(week1.days.length, equals(5));

      // Day 1: Arms
      final armsDay = week1.days.firstWhere((d) => d.id == 'w1-arms');
      expect(armsDay.name, equals('Arms'));
      expect(armsDay.blocks.length, equals(8));

      // Check Rest Pause Block (Arms Block 1)
      final rpBlock = armsDay.blocks.first;
      expect(rpBlock.type, equals('restPause'));
      expect(rpBlock.exercises.first.logMode, equals('cumulative'));
      expect(rpBlock.exercises.first.repTarget, equals(100));

      // Check Superset Block (Arms Block 2)
      final ssBlock = armsDay.blocks[1];
      expect(ssBlock.type, equals('superset'));
      expect(ssBlock.exercises.length, equals(2));

      // Check Failure Log Mode (Arms Block 4)
      final failureBlock = armsDay.blocks[3];
      expect(failureBlock.exercises.first.logMode, equals('failure'));

      // Check Incomplete Prescription Flag
      expect(rpBlock.exercises.first.prescriptionComplete, isFalse);
    });

    test('Parses the complete four-week program and bonus day', () {
      final file = File('assets/programs/program_full.json');
      expect(file.existsSync(), isTrue);
      final program = ProgramModel.fromJson(
        jsonDecode(file.readAsStringSync()) as Map<String, dynamic>,
      );

      expect(program.weeks.length, equals(4));
      expect(program.weeks.expand((week) => week.days).length, equals(20));
      expect(program.bonusDay?.title, equals('Say Uncle!'));
      expect(program.openItems, isNotEmpty);
      final scalarScheme = program.weeks[1].days
          .expand((day) => day.blocks)
          .expand((block) => block.exercises)
          .firstWhere((exercise) => exercise.id == 'w2-ch-03')
          .repScheme;
      expect(scalarScheme, equals([20]));
    });

    test('Serializes to JSON and back cleanly', () {
      final file = File('assets/programs/program_full.json');
      final jsonString = file.readAsStringSync();
      final Map<String, dynamic> originalMap = jsonDecode(jsonString);

      final program = ProgramModel.fromJson(originalMap);
      final reserializedMap = program.toJson();

      final reParsedProgram = ProgramModel.fromJson(reserializedMap);
      expect(reParsedProgram.programId, equals(program.programId));
      expect(
        reParsedProgram.weeks.first.days.length,
        equals(program.weeks.first.days.length),
      );
    });

    test('Normalizes the simple track format (reps, targetReps, duration)', () {
      ExerciseModel parse(Map<String, dynamic> extra) => ExerciseModel.fromJson(
        {'id': 'e', 'order': 1, 'name': 'Move', 'targetSets': 3, ...extra},
      );

      final reps = parse({'targetReps': 8, 'logMode': 'reps'});
      expect(reps.logMode, 'repsOnly');
      expect(reps.repScheme, [8, 8, 8]);

      final hold = parse({'durationSeconds': 30, 'logMode': 'time'});
      expect(hold.logMode, 'time');
      expect(hold.repScheme, [30]);
      expect(hold.repUnit, 'sec');

      final explicit = parse({
        'repScheme': [60],
        'repUnit': 'sec',
        'logMode': 'time',
      });
      expect(explicit.repScheme, [60]);
    });

    test('Uses a configured exercise video or a Shorts search fallback', () {
      final configured = ExerciseModel(
        id: 'configured',
        order: 1,
        name: 'Bench Press',
        targetSets: 3,
        logMode: 'weightReps',
        videoUrl: 'https://youtube.com/shorts/example',
      );
      final fallback = ExerciseModel(
        id: 'fallback',
        order: 2,
        name: 'Cable Row',
        targetSets: 3,
        logMode: 'weightReps',
      );

      expect(
        configured.exerciseVideoUri.toString(),
        'https://youtube.com/shorts/example',
      );
      expect(fallback.exerciseVideoUri.host, 'www.youtube.com');
      expect(fallback.exerciseVideoUri.path, '/results');
      expect(
        fallback.exerciseVideoUri.queryParameters['search_query'],
        contains('Cable Row'),
      );
      expect(
        fallback.exerciseVideoUri.queryParameters['search_query'],
        contains('shorts'),
      );
    });

    test(
      'Hardens numeric casts when JSON delivers doubles instead of ints',
      () {
        final json = {
          'schemaVersion': 2.0,
          'programId': 'num-test',
          'programName': 'Numeric Resilience',
          'daysPerWeek': 3.0,
          'localVersion': 4.0,
          'marketplaceVersion': 2.0,
          'weeklySets': {
            'chest': {'direct': 9.0, 'indirect': 3.0, 'effective': 10.5},
          },
          'weeks': [
            {
              'number': 1.0,
              'id': 'w1',
              'title': 'Week 1',
              'days': [
                {
                  'id': 'd1',
                  'name': 'Day 1',
                  'order': 1.0,
                  'estimatedDurationSeconds': 2400.0,
                  'blocks': [
                    {
                      'id': 'b1',
                      'name': 'Block 1',
                      'type': 'straight',
                      'targetSets': 3.0,
                      'dropsPerSet': 2.0,
                      'restSeconds': 90.0,
                      'exercises': [
                        {
                          'id': 'e1',
                          'order': 1.0,
                          'name': 'Bench Press',
                          'targetSets': 3.0,
                          'repScheme': [8.0, 10.0],
                          'repTarget': 10.0,
                          'logMode': 'weightReps',
                          'distanceMeters': 100,
                        },
                        {
                          'id': 'e2',
                          'order': 2.0,
                          'name': 'Plank',
                          'targetSets': 2.0,
                          'durationSeconds': 45.0,
                          'logMode': 'time',
                        },
                        {
                          'id': 'e3',
                          'order': 3.0,
                          'name': 'Push-up',
                          'targetSets': 2.0,
                          'targetReps': 15.0,
                          'logMode': 'reps',
                        },
                      ],
                    },
                  ],
                },
              ],
            },
          ],
        };

        final parsed = ProgramModel.fromJson(json);
        expect(parsed.schemaVersion, 2);
        expect(parsed.daysPerWeek, 3);
        expect(parsed.localVersion, 4);
        expect(parsed.marketplaceVersion, 2);
        expect(parsed.weeklySets['chest']?.direct, 9);
        expect(parsed.weeklySets['chest']?.indirect, 3);
        expect(parsed.weeks.single.number, 1);
        final day = parsed.weeks.single.days.single;
        expect(day.order, 1);
        expect(day.estimatedDurationSeconds, 2400);
        final block = day.blocks.single;
        expect(block.targetSets, 3);
        expect(block.dropsPerSet, 2);
        expect(block.restSeconds, 90);
        expect(block.exercises[0].repScheme, [8, 10]);
        expect(block.exercises[0].repTarget, 10);
        expect(block.exercises[0].distanceMeters, 100.0);
        expect(block.exercises[1].repScheme, [45]);
        expect(block.exercises[2].repScheme, [15, 15]);
        expect(block.exercises[2].logMode, 'repsOnly');
      },
    );

    test(
      'Supports track metadata, copyWith, and cloneAsCustom with fresh unique IDs',
      () {
        final library = LibraryModel.fromJson(
          jsonDecode(File('assets/library/library.json').readAsStringSync())
              as Map<String, dynamic>,
        );
        final split = ProgramModel.fromJson(
          jsonDecode(
                File('assets/programs/split_gym_full_3.json').readAsStringSync(),
              )
              as Map<String, dynamic>,
        ).copyWith(
          sourceType: 'marketplace',
          trackKind: 'split',
          marketplaceTrackId: 'mp-123',
          marketplaceVersion: 3,
          authorUserId: 'user-abc',
        );

        expect(split.isSplit, isTrue);
        expect(split.isRepeatingSplit, isFalse);

        final cloned = split.cloneAsCustom(
          newProgramId: 'custom-gym-full',
          newName: 'My Gym Full Body',
          isRepeatingSplit: true,
          library: library,
        );

        expect(cloned.programId, 'custom-gym-full');
        expect(cloned.programName, 'My Gym Full Body');
        expect(cloned.sourceType, 'custom');
        expect(cloned.trackKind, 'split');
        expect(cloned.isRepeatingSplit, isTrue);
        expect(cloned.localVersion, 1);
        expect(cloned.sourceTrackId, 'split-gym-full-3');
        expect(cloned.marketplaceTrackId, isNull);
        expect(cloned.marketplaceVersion, isNull);
        expect(cloned.authorUserId, isNull);
        expect(cloned.weeklySets, isNotEmpty);

        final originalExerciseIds = split.weeks
            .expand((w) => w.days)
            .expand((d) => d.blocks)
            .expand((b) => b.exercises)
            .map((e) => e.id)
            .toSet();
        final clonedExercises = cloned.weeks
            .expand((w) => w.days)
            .expand((d) => d.blocks)
            .expand((b) => b.exercises)
            .toList();
        final clonedIds = clonedExercises.map((e) => e.id).toSet();

        expect(clonedIds.length, clonedExercises.length);
        expect(clonedIds.intersection(originalExerciseIds), isEmpty);
        for (final ex in clonedExercises) {
          expect(ex.id, isNot(equals(ex.libraryId)));
        }
      },
    );

    test(
      'computeWeeklySetsFromLibrary matches stored weeklySets across all 8 bundled splits',
      () {
        final library = LibraryModel.fromJson(
          jsonDecode(File('assets/library/library.json').readAsStringSync())
              as Map<String, dynamic>,
        );

        for (final entry in ProgramRepository.bundledSplitAssets.entries) {
          final split = ProgramModel.fromJson(
            jsonDecode(File(entry.value).readAsStringSync())
                as Map<String, dynamic>,
          );
          final computed = split.computeWeeklySetsFromLibrary(library);
          expect(
            computed.keys.toSet(),
            split.weeklySets.keys.toSet(),
            reason: entry.key,
          );
          for (final muscle in split.weeklySets.keys) {
            expect(
              computed[muscle]!.direct,
              split.weeklySets[muscle]!.direct,
              reason: '${entry.key}/$muscle direct',
            );
            expect(
              computed[muscle]!.indirect,
              split.weeklySets[muscle]!.indirect,
              reason: '${entry.key}/$muscle indirect',
            );
            expect(
              computed[muscle]!.effective,
              closeTo(split.weeklySets[muscle]!.effective, 0.5),
              reason: '${entry.key}/$muscle effective',
            );
          }
        }
      },
    );
  });
}
