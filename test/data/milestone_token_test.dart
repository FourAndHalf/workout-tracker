import 'package:fitness_tracker/data/models/milestone_token.dart';
import 'package:fitness_tracker/features/home/home_providers.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('baseWorkoutMilestones & isWorkoutMilestone', () {
    test('baseWorkoutMilestones matches fixed progression', () {
      expect(baseWorkoutMilestones, [1, 5, 10, 25, 50, 75, 100]);
    });

    test('isWorkoutMilestone validates base and 150+50k steps', () {
      for (final valid in [1, 5, 10, 25, 50, 75, 100, 150, 200, 250, 500]) {
        expect(isWorkoutMilestone(valid), isTrue, reason: '$valid should be valid');
      }
      for (final invalid in [-5, 0, 2, 3, 11, 24, 99, 101, 125, 149, 175]) {
        expect(isWorkoutMilestone(invalid), isFalse, reason: '$invalid should be invalid');
      }
    });
  });

  group('milestonesReachedForCount & nextMilestoneTarget', () {
    test('milestonesReachedForCount returns ascending milestones up to count', () {
      expect(milestonesReachedForCount(-1), isEmpty);
      expect(milestonesReachedForCount(0), isEmpty);
      expect(milestonesReachedForCount(1), [1]);
      expect(milestonesReachedForCount(5), [1, 5]);
      expect(milestonesReachedForCount(10), [1, 5, 10]);
      expect(milestonesReachedForCount(25), [1, 5, 10, 25]);
      expect(milestonesReachedForCount(50), [1, 5, 10, 25, 50]);
      expect(milestonesReachedForCount(75), [1, 5, 10, 25, 50, 75]);
      expect(milestonesReachedForCount(100), [1, 5, 10, 25, 50, 75, 100]);
      expect(milestonesReachedForCount(150), [1, 5, 10, 25, 50, 75, 100, 150]);
      expect(
        milestonesReachedForCount(200),
        [1, 5, 10, 25, 50, 75, 100, 150, 200],
      );
      expect(
        milestonesReachedForCount(210),
        [1, 5, 10, 25, 50, 75, 100, 150, 200],
      );
    });

    test('nextMilestoneTarget matches nextWorkoutMilestone across boundaries', () {
      for (final count in [0, 1, 4, 5, 9, 10, 24, 25, 49, 50, 74, 75, 99, 100, 149, 150, 199, 200]) {
        expect(
          nextMilestoneTarget(count),
          nextWorkoutMilestone(count),
          reason: 'count=$count',
        );
      }
      expect(nextMilestoneTarget(0), 1);
      expect(nextMilestoneTarget(1), 5);
      expect(nextMilestoneTarget(100), 150);
      expect(nextMilestoneTarget(150), 200);
      expect(nextMilestoneTarget(200), 250);
    });
  });

  group('specForMilestone', () {
    test('produces distinct non-empty titles, stamps, codes, and progressive geometry', () {
      const steps = [1, 5, 10, 25, 50, 75, 100, 150, 200];
      final specs = [for (final s in steps) specForMilestone(s)];

      expect(specs.map((s) => s.code).toSet(), hasLength(steps.length));
      expect(specs.map((s) => s.title).toSet(), hasLength(steps.length));
      expect(specs.map((s) => s.stampLabel).toSet(), hasLength(steps.length));
      for (final s in specs) {
        expect(s.title, isNotEmpty);
        expect(s.subtitle, isNotEmpty);
        expect(s.stampLabel, isNotEmpty);
      }

      expect(specs[0].tier, MilestoneTier.entry);
      expect(specs[0].boltCount, 0);
      expect(specs[0].tickCount, 0);
      expect(specs[0].hasDoubleRim, isFalse);

      expect(specs[1].boltCount, 2);
      expect(specs[2].tier, MilestoneTier.foundation);
      expect(specs[2].tickCount, 12);
      expect(specs[3].boltCount, 4);
      expect(specs[3].tickCount, 16);

      expect(specs[4].tier, MilestoneTier.veteran);
      expect(specs[4].hasDashedHub, isTrue);
      expect(specs[5].tier, MilestoneTier.veteran);
      expect(specs[5].hasDashedHub, isTrue);

      expect(specs[6].tier, MilestoneTier.centurion);
      expect(specs[6].hasDoubleRim, isTrue);
      expect(specs[6].masterRank, 0);

      expect(specs[7].tier, MilestoneTier.master);
      expect(specs[7].hasDoubleRim, isTrue);
      expect(specs[7].masterRank, 1);
      expect(specs[7].title, 'Master Plate · 150');

      expect(specs[8].tier, MilestoneTier.master);
      expect(specs[8].hasDoubleRim, isTrue);
      expect(specs[8].masterRank, 2);
      expect(specs[8].title, 'Master Plate · 200');
    });

    test('throws ArgumentError on invalid milestone counts', () {
      for (final invalid in [-1, 0, 2, 7, 99, 101, 125, 175]) {
        expect(
          () => specForMilestone(invalid),
          throwsArgumentError,
          reason: '$invalid should throw ArgumentError',
        );
      }
    });
  });

  group('MilestoneCollectionState & upcomingMilestonesFor', () {
    test('highestEarned and workoutsRemaining compute accurately', () {
      const empty = MilestoneCollectionState(
        totalWorkouts: 0,
        earnedTokens: [],
        nextTarget: 1,
      );
      expect(empty.highestEarned, isNull);
      expect(empty.workoutsRemaining, 1);

      final t1 = EarnedMilestoneToken(
        spec: specForMilestone(1),
        unlockedAt: DateTime(2026, 1, 1),
        workoutCountAtUnlock: 1,
      );
      final t5 = EarnedMilestoneToken(
        spec: specForMilestone(5),
        unlockedAt: DateTime(2026, 1, 5),
        workoutCountAtUnlock: 5,
      );
      final state = MilestoneCollectionState(
        totalWorkouts: 7,
        earnedTokens: [t1, t5],
        nextTarget: 10,
      );
      expect(state.highestEarned, t5);
      expect(state.workoutsRemaining, 3);
    });

    test('upcomingMilestonesFor excludes already-earned tokens even when totalWorkouts is lower after partial clear', () {
      final earned = [
        for (final m in [1, 5, 10])
          EarnedMilestoneToken(
            spec: specForMilestone(m),
            unlockedAt: DateTime(2026, 2, m),
            workoutCountAtUnlock: m,
          ),
      ];
      // Simulate partial deletion leaving totalWorkouts == 2, nextTarget == 5,
      // while [1, 5, 10] remain permanently earned.
      final state = MilestoneCollectionState(
        totalWorkouts: 2,
        earnedTokens: earned,
        nextTarget: nextMilestoneTarget(2),
      );

      final upcoming = upcomingMilestonesFor(state);
      final counts = [for (final s in upcoming) s.milestoneCount];

      expect(counts, [25, 50, 75, 100]);
      expect(counts.contains(1), isFalse);
      expect(counts.contains(5), isFalse);
      expect(counts.contains(10), isFalse);
    });

    test('upcomingMilestonesFor includes 150+ next target when all base milestones are earned', () {
      final earned = [
        for (final m in baseWorkoutMilestones)
          EarnedMilestoneToken(
            spec: specForMilestone(m),
            unlockedAt: DateTime(2026, 3, 1),
            workoutCountAtUnlock: m,
          ),
      ];
      final state = MilestoneCollectionState(
        totalWorkouts: 105,
        earnedTokens: earned,
        nextTarget: nextMilestoneTarget(105),
      );

      final upcoming = upcomingMilestonesFor(state);
      expect([for (final s in upcoming) s.milestoneCount], [150]);
    });

    test('handles 99/100/101/149/150/151 and 1000+ workout boundaries', () {
      expect(milestonesReachedForCount(99), [1, 5, 10, 25, 50, 75]);
      expect(milestonesReachedForCount(100), [1, 5, 10, 25, 50, 75, 100]);
      expect(milestonesReachedForCount(101), [1, 5, 10, 25, 50, 75, 100]);
      expect(milestonesReachedForCount(149), [1, 5, 10, 25, 50, 75, 100]);
      expect(milestonesReachedForCount(150), [1, 5, 10, 25, 50, 75, 100, 150]);
      expect(milestonesReachedForCount(151), [1, 5, 10, 25, 50, 75, 100, 150]);

      expect(isWorkoutMilestone(1000), isTrue);
      expect(isWorkoutMilestone(1001), isFalse);
      final reached1000 = milestonesReachedForCount(1000);
      expect(reached1000.length, 25);
      expect(reached1000.last, 1000);
      expect(nextMilestoneTarget(1000), 1050);
      expect(nextMilestoneTarget(1000), nextWorkoutMilestone(1000));

      final spec1000 = specForMilestone(1000);
      expect(spec1000.code, 'plate_1000');
      expect(spec1000.title, 'Master Plate · 1000');
      expect(spec1000.stampLabel, '1000');
      expect(spec1000.tier, MilestoneTier.master);
      expect(spec1000.masterRank, 18);
      expect(spec1000.hasDoubleRim, isTrue);
    });
  });
}
