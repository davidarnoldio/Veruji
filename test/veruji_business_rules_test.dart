import 'package:flutter_test/flutter_test.dart';
import 'package:langkah_karier/app/state/app_state.dart';
import 'package:langkah_karier/app/state/proposal_models.dart';
import 'package:langkah_karier/features/assessment/data/question_mock_data.dart';
import 'package:langkah_karier/features/assessment/domain/competency_scoring.dart';
import 'package:langkah_karier/features/assessment/domain/question.dart';
import 'package:langkah_karier/features/home/domain/utc_daily_quest_engine.dart';
import 'package:langkah_karier/features/level_map/domain/level_node.dart';
import 'package:langkah_karier/features/proctoring/cbt_face_proctoring_controller.dart';

void main() {
  group('1. Pusat Pembelajaran & Penguncian Bidang', () {
    test('Nilai 84 tidak membuka bab berikutnya, nilai 85 membuka bab berikutnya', () {
      final state = AppState();
      state.selectTrack(CareerTrack.frontend);

      state.recordAssessmentResult(
        const AssessmentResult(
          level: 1,
          score: 84,
          passed: false,
          terminatedByViolation: false,
          records: <QuestionAnswerRecord>[],
          nextRecommendedDifficulty: QuestionDifficulty.medium,
        ),
      );
      expect(state.unlockedLevel, 1);
      expect(state.completedLevelCount, 0);

      state.recordAssessmentResult(
        const AssessmentResult(
          level: 1,
          score: 85,
          passed: true,
          terminatedByViolation: false,
          records: <QuestionAnswerRecord>[],
          nextRecommendedDifficulty: QuestionDifficulty.medium,
        ),
      );
      expect(state.unlockedLevel, 2);
      expect(state.completedLevelCount, 1);
    });

    test('5 bab belum membuka Tes Kompeten; 6 bab membuka Tes Kompeten tetapi TIDAK membuka pergantian bidang; 10 bab membuka pergantian bidang', () {
      final state = AppState();
      state.selectTrack(CareerTrack.frontend);

      for (var lvl = 1; lvl <= 5; lvl++) {
        state.recordAssessmentResult(
          AssessmentResult(
            level: lvl,
            score: 88,
            passed: true,
            terminatedByViolation: false,
            records: const <QuestionAnswerRecord>[],
            nextRecommendedDifficulty: QuestionDifficulty.medium,
          ),
        );
      }
      expect(state.completedLevelCount, 5);
      expect(state.isFinalCompetencyUnlocked, isFalse);
      expect(state.canSwitchTrack, isFalse);

      // Bab 6 selesai (60%) -> Tes Kompeten terbuka, pergantian bidang tetap terkunci!
      state.recordAssessmentResult(
        const AssessmentResult(
          level: 6,
          score: 90,
          passed: true,
          terminatedByViolation: false,
          records: <QuestionAnswerRecord>[],
          nextRecommendedDifficulty: QuestionDifficulty.medium,
        ),
      );
      expect(state.completedLevelCount, 6);
      expect(state.isFinalCompetencyUnlocked, isTrue);
      expect(state.canSwitchTrack, isFalse);
      expect(state.selectTrack(CareerTrack.backend), isFalse);

      // Mengulang Bab 1 yang sudah lulus tidak menggandakan progres
      state.recordAssessmentResult(
        const AssessmentResult(
          level: 1,
          score: 95,
          passed: true,
          terminatedByViolation: false,
          records: <QuestionAnswerRecord>[],
          nextRecommendedDifficulty: QuestionDifficulty.hard,
        ),
      );
      expect(state.completedLevelCount, 6);

      // Selesaikan Bab 7-10 (100%) -> pergantian bidang terbuka!
      for (var lvl = 7; lvl <= 10; lvl++) {
        state.recordAssessmentResult(
          AssessmentResult(
            level: lvl,
            score: 90,
            passed: true,
            terminatedByViolation: false,
            records: const <QuestionAnswerRecord>[],
            nextRecommendedDifficulty: QuestionDifficulty.hard,
          ),
        );
      }
      expect(state.completedLevelCount, 10);
      expect(state.canSwitchTrack, isTrue);
    });

    test('Progres tiap bidang independen (Frontend 100% -> Backend 0% -> kembali Frontend 100%)', () {
      final state = AppState();
      state.selectTrack(CareerTrack.frontend);
      for (var lvl = 1; lvl <= 10; lvl++) {
        state.recordAssessmentResult(
          AssessmentResult(
            level: lvl,
            score: 92,
            passed: true,
            terminatedByViolation: false,
            records: const <QuestionAnswerRecord>[],
            nextRecommendedDifficulty: QuestionDifficulty.hard,
          ),
        );
      }
      expect(state.completedLevelCount, 10);

      // Pindah ke Backend -> mulai dari 0%
      expect(state.selectTrack(CareerTrack.backend), isTrue);
      expect(state.selectedTrack, CareerTrack.backend);
      expect(state.completedLevelCount, 0);
      expect(state.unlockedLevel, 1);

      // Kembali ke Frontend (masih 0% di Backend sehingga boleh pindah) -> pulihkan 100%
      expect(state.selectTrack(CareerTrack.frontend), isTrue);
      expect(state.completedLevelCount, 10);
      expect(state.isFinalCompetencyUnlocked, isTrue);
    });
  });

  group('2. Tes Kompeten Config & Scoring + Bonus Kecepatan', () {
    test('Konfigurasi 8 soal (2-4-2) dan durasi 600s/1800s/3000s = 5400s', () {
      expect(CompetencyExamConfig.questionCount, 8);
      expect(CompetencyExamConfig.easy.questionCount, 2);
      expect(CompetencyExamConfig.easy.durationSeconds, 600);
      expect(CompetencyExamConfig.medium.questionCount, 4);
      expect(CompetencyExamConfig.medium.durationSeconds, 1800);
      expect(CompetencyExamConfig.hard.questionCount, 2);
      expect(CompetencyExamConfig.hard.durationSeconds, 3000);
      expect(CompetencyExamConfig.totalDurationSeconds, 5400);

      final qs = QuestionMockData.finalCompetencyQuestionsFor(
        track: CareerTrack.frontend,
        jobRequirements: 'React, TypeScript, REST API',
      );
      expect(CompetencyExamConfig.isValidDistribution(qs), isTrue);
    });

    test('Simulasi wajib: Easy 1/2 (7m), Medium 3/4 (24m), Hard 2/2 (40m) = 91.875 -> 91.88 LULUS', () {
      final result = CompetencyScoreCalculator.calculate(
        easyCorrectCount: 1,
        easyElapsedMs: 7 * 60 * 1000,
        mediumCorrectCount: 3,
        mediumElapsedMs: 24 * 60 * 1000,
        hardCorrectCount: 2,
        hardElapsedMs: 40 * 60 * 1000,
      );

      expect(result.easy.baseScore, 5.0);
      expect(result.easy.bonusScore, 0.25);
      expect(result.medium.baseScore, 22.5);
      expect(result.medium.bonusScore, 1.125);
      expect(result.hard.baseScore, 60.0);
      expect(result.hard.bonusScore, 3.0);
      expect(result.totalBaseScore, 87.5);
      expect(result.totalEligibleBonus, 4.375);
      expect(result.appliedBonus, 4.375);
      expect(result.actualFinalScore, 91.875);
      expect(result.formattedFinalScore, '91.88');
      expect(result.passed, isTrue);
    });

    test('Batas waktu bonus eksklusif (< bukan <=) untuk Mudah, Sedang, dan Sulit', () {
      // 509.999s -> bonus, 510.000s -> tidak bonus
      final easyBefore = CompetencyScoreCalculator.calculate(
        easyCorrectCount: 1,
        easyElapsedMs: 509999,
        mediumCorrectCount: 0,
        mediumElapsedMs: 1800000,
        hardCorrectCount: 0,
        hardElapsedMs: 3000000,
      );
      expect(easyBefore.easy.bonusEligible, isTrue);
      expect(easyBefore.easy.bonusScore, 0.25);

      final easyExact = CompetencyScoreCalculator.calculate(
        easyCorrectCount: 1,
        easyElapsedMs: 510000,
        mediumCorrectCount: 0,
        mediumElapsedMs: 1800000,
        hardCorrectCount: 0,
        hardElapsedMs: 3000000,
      );
      expect(easyExact.easy.bonusEligible, isFalse);
      expect(easyExact.easy.bonusScore, 0.0);

      // 1529.999s -> bonus, 1530.000s -> tidak bonus
      final medBefore = CompetencyScoreCalculator.calculate(
        easyCorrectCount: 0,
        easyElapsedMs: 600000,
        mediumCorrectCount: 1,
        mediumElapsedMs: 1529999,
        hardCorrectCount: 0,
        hardElapsedMs: 3000000,
      );
      expect(medBefore.medium.bonusEligible, isTrue);
      expect(medBefore.medium.bonusScore, 0.375);

      final medExact = CompetencyScoreCalculator.calculate(
        easyCorrectCount: 0,
        easyElapsedMs: 600000,
        mediumCorrectCount: 1,
        mediumElapsedMs: 1530000,
        hardCorrectCount: 0,
        hardElapsedMs: 3000000,
      );
      expect(medExact.medium.bonusEligible, isFalse);
      expect(medExact.medium.bonusScore, 0.0);

      // 2549.999s -> bonus, 2550.000s -> tidak bonus
      final hardBefore = CompetencyScoreCalculator.calculate(
        easyCorrectCount: 0,
        easyElapsedMs: 600000,
        mediumCorrectCount: 0,
        mediumElapsedMs: 1800000,
        hardCorrectCount: 1,
        hardElapsedMs: 2549999,
      );
      expect(hardBefore.hard.bonusEligible, isTrue);
      expect(hardBefore.hard.bonusScore, 1.5);

      final hardExact = CompetencyScoreCalculator.calculate(
        easyCorrectCount: 0,
        easyElapsedMs: 600000,
        mediumCorrectCount: 0,
        mediumElapsedMs: 1800000,
        hardCorrectCount: 1,
        hardElapsedMs: 2550000,
      );
      expect(hardExact.hard.bonusEligible, isFalse);
      expect(hardExact.hard.bonusScore, 0.0);
    });

    test('Nilai dasar 100 tidak memakai bonus, diskualifikasi = 0, batas kelulusan 90', () {
      final perfect = CompetencyScoreCalculator.calculate(
        easyCorrectCount: 2,
        easyElapsedMs: 100000,
        mediumCorrectCount: 4,
        mediumElapsedMs: 100000,
        hardCorrectCount: 2,
        hardElapsedMs: 100000,
      );
      expect(perfect.totalBaseScore, 100.0);
      expect(perfect.totalEligibleBonus, 5.0);
      expect(perfect.appliedBonus, 0.0);
      expect(perfect.actualFinalScore, 100.0);
      expect(perfect.passed, isTrue);

      final dq = CompetencyScoreCalculator.calculate(
        easyCorrectCount: 2,
        easyElapsedMs: 100000,
        mediumCorrectCount: 4,
        mediumElapsedMs: 100000,
        hardCorrectCount: 2,
        hardElapsedMs: 100000,
        disqualified: true,
      );
      expect(dq.actualFinalScore, 0.0);
      expect(dq.appliedBonus, 0.0);
      expect(dq.passed, isFalse);

      // 0 easy + 4 medium (30) + 2 hard (60) = 90.0 tepat -> LULUS
      final exactPass = CompetencyScoreCalculator.calculate(
        easyCorrectCount: 0,
        easyElapsedMs: 600000,
        mediumCorrectCount: 4,
        mediumElapsedMs: 1800000,
        hardCorrectCount: 2,
        hardElapsedMs: 3000000,
      );
      expect(exactPass.actualFinalScore, 90.0);
      expect(exactPass.passed, isTrue);

      // 1 easy (5) + 3 medium (22.5) + 2 hard (60) = 87.5 tanpa bonus -> GAGAL
      final fail = CompetencyScoreCalculator.calculate(
        easyCorrectCount: 1,
        easyElapsedMs: 600000,
        mediumCorrectCount: 3,
        mediumElapsedMs: 1800000,
        hardCorrectCount: 2,
        hardElapsedMs: 3000000,
      );
      expect(fail.actualFinalScore, 87.5);
      expect(fail.passed, isFalse);
    });
  });

  group('3. Pengawasan Proctoring (> 3 detik, 1 kejadian = 1 peringatan, 3 = diskualifikasi)', () {
    test('2s tidak memicu, tepat 3s tidak memicu, >3s memicu 1x meski berlanjut 10s, 3 kejadian -> diskualifikasi', () {
      final tracker = ProctoringEpisodeTracker(thresholdMs: 3000, maxViolations: 3);
      final t0 = DateTime.utc(2027, 1, 1, 0, 0, 0);

      // Kejadian 1: 2 detik -> 0
      expect(tracker.recordSample(hasAnomaly: true, now: t0).triggered, isFalse);
      expect(
        tracker.recordSample(hasAnomaly: true, now: t0.add(const Duration(seconds: 2))).triggered,
        isFalse,
      );
      // Tepat 3,000 detik -> belum melewati batas
      expect(
        tracker.recordSample(hasAnomaly: true, now: t0.add(const Duration(milliseconds: 3000))).triggered,
        isFalse,
      );
      // 3,001 ms -> memicu peringatan 1
      expect(
        tracker.recordSample(hasAnomaly: true, now: t0.add(const Duration(milliseconds: 3001))).triggered,
        isTrue,
      );
      expect(tracker.violationCount, 1);
      // Tetap anomali hingga 10 detik -> TIDAK menggandakan peringatan!
      expect(
        tracker.recordSample(hasAnomaly: true, now: t0.add(const Duration(seconds: 10))).triggered,
        isFalse,
      );
      expect(tracker.violationCount, 1);

      // Kembali normal, lalu kejadian 2 (> 3 detik) -> peringatan 2
      tracker.recordSample(hasAnomaly: false, now: t0.add(const Duration(seconds: 11)));
      tracker.recordSample(hasAnomaly: true, now: t0.add(const Duration(seconds: 12)));
      expect(
        tracker.recordSample(hasAnomaly: true, now: t0.add(const Duration(seconds: 16))).triggered,
        isTrue,
      );
      expect(tracker.violationCount, 2);
      expect(tracker.isDisqualified, isFalse);

      // Kembali normal, lalu kejadian 3 (> 3 detik) -> peringatan 3 & diskualifikasi
      tracker.recordSample(hasAnomaly: false, now: t0.add(const Duration(seconds: 17)));
      tracker.recordSample(hasAnomaly: true, now: t0.add(const Duration(seconds: 18)));
      expect(
        tracker.recordSample(hasAnomaly: true, now: t0.add(const Duration(seconds: 22))).triggered,
        isTrue,
      );
      expect(tracker.violationCount, 3);
      expect(tracker.isDisqualified, isTrue);
    });
  });

  group('4. Daily Quest UTC, Review H-1, dan Isolasi Lowongan', () {
    test('Pembukaan Daily Quest berdasarkan pergantian tanggal UTC (termasuk pergantian tahun)', () {
      // 1 Jan 06:50 WIB == 31 Des 23:50 UTC -> terbuka 1 Jan 00:00 UTC (10 menit kemudian, bukan 24 jam!)
      final completedDec31Utc = DateTime.utc(2026, 12, 31, 23, 50);
      final firstAvail = UtcDailyQuestEngine.computeFirstAvailableAtUtc(completedDec31Utc);
      expect(firstAvail, DateTime.utc(2027, 1, 1, 0, 0, 0));

      // Pukul 23:59 UTC masih terkunci
      final beforeMidnight = UtcDailyQuestEngine.evaluate(
        competencyPassed: true,
        interviewCompleted: true,
        competencyCompletedAtUtc: completedDec31Utc,
        interviewCompletedAtUtc: completedDec31Utc,
        persistedFirstAvailableAtUtc: firstAvail,
        completedUtcDateKeys: const <String>[],
        serverNowUtc: DateTime.utc(2026, 12, 31, 23, 59, 59),
      );
      expect(beforeMidnight.isUnlocked, isFalse);

      // Tepat 00:00:00 UTC 1 Jan 2027 -> TERBUKA!
      final atMidnight = UtcDailyQuestEngine.evaluate(
        competencyPassed: true,
        interviewCompleted: true,
        competencyCompletedAtUtc: completedDec31Utc,
        interviewCompletedAtUtc: completedDec31Utc,
        persistedFirstAvailableAtUtc: firstAvail,
        completedUtcDateKeys: const <String>[],
        serverNowUtc: DateTime.utc(2027, 1, 1, 0, 0, 0),
      );
      expect(atMidnight.isUnlocked, isTrue);
      expect(atMidnight.todayUtcKey, '2027-01-01');
      expect(atMidnight.missedUtcDays, 0);
      expect(atMidnight.recommendedQuestionCount, 4);

      // Melewatkan 2 hari (1 Jan & 2 Jan) -> cek pada 3 Jan -> missedUtcDays = 2, soal = 6 (idempoten)
      final after2Missed = UtcDailyQuestEngine.evaluate(
        competencyPassed: true,
        interviewCompleted: true,
        competencyCompletedAtUtc: completedDec31Utc,
        interviewCompletedAtUtc: completedDec31Utc,
        persistedFirstAvailableAtUtc: firstAvail,
        completedUtcDateKeys: const <String>[],
        serverNowUtc: DateTime.utc(2027, 1, 3, 5, 0, 0),
      );
      expect(after2Missed.missedUtcDays, 2);
      expect(after2Missed.recommendedQuestionCount, 6);
    });

    test('Review H-1 terbuka H-1 sebelum jadwal wawancara perusahaan & diperbarui saat jadwal berubah', () {
      final interviewDate = DateTime(2027, 1, 10);
      expect(
        UtcDailyQuestEngine.isH1ReviewAvailable(
          companyInterviewDate: interviewDate,
          now: DateTime(2027, 1, 8),
        ),
        isFalse,
      );
      expect(
        UtcDailyQuestEngine.isH1ReviewAvailable(
          companyInterviewDate: interviewDate,
          now: DateTime(2027, 1, 9),
        ),
        isTrue,
      );
    });

    test('Dua lowongan independen: lulus Perusahaan A tidak membuka Wawancara Perusahaan B, dan Pending Grading tidak membuka wawancara', () {
      final state = AppState();
      state.selectTrack(CareerTrack.backend);

      state.addApplication(
        const JobApplication(
          id: 'app_a',
          companyName: 'Perusahaan A',
          position: 'Backend Laravel',
          track: CareerTrack.backend,
          appliedAtLabel: 'Hari ini',
          status: ApplicationStatus.waiting,
          requirementsSummary: 'Laravel, MySQL',
        ),
      );
      state.addApplication(
        const JobApplication(
          id: 'app_b',
          companyName: 'Perusahaan B',
          position: 'Backend Go',
          track: CareerTrack.backend,
          appliedAtLabel: 'Hari ini',
          status: ApplicationStatus.waiting,
          requirementsSummary: 'Golang, PostgreSQL',
        ),
      );

      // Pending Grading pada Perusahaan B tidak boleh membuka wawancara
      state.recordAssessmentResult(
        const AssessmentResult(
          level: 6,
          score: 0,
          passed: false,
          terminatedByViolation: false,
          records: <QuestionAnswerRecord>[],
          nextRecommendedDifficulty: QuestionDifficulty.medium,
          isFinalCompetencyExam: true,
          pendingGrading: true,
          jobApplicationId: 'app_b',
        ),
      );
      expect(state.isInterviewUnlockedForApplication('app_b'), isFalse);

      // Lulus Perusahaan A (>= 90) -> hanya Perusahaan A yang terbuka!
      state.recordAssessmentResult(
        const AssessmentResult(
          level: 6,
          score: 92,
          actualScore: 91.875,
          passed: true,
          terminatedByViolation: false,
          records: <QuestionAnswerRecord>[],
          nextRecommendedDifficulty: QuestionDifficulty.hard,
          isFinalCompetencyExam: true,
          jobApplicationId: 'app_a',
        ),
      );
      expect(state.isInterviewUnlockedForApplication('app_a'), isTrue);
      expect(state.isInterviewUnlockedForApplication('app_b'), isFalse);
      // Tanpa jobApplicationId eksplisit -> WAJIB ditolak (tidak boleh fallback ke sembarang lowongan!)
      expect(state.isInterviewUnlockedForApplication(null), isFalse);
      expect(state.isInterviewUnlockedForApplication(''), isFalse);
    });
  });

  group('5. Audit Regression: 720 Scoring Combinations, Serialization, & UTC Leap Year', () {
    test('Exhaustive 720-combination scoring regression matches exact milli-point formula', () {
      var combinations = 0;
      for (var easy = 0; easy <= 2; easy++) {
        for (var med = 0; med <= 4; med++) {
          for (var hard = 0; hard <= 2; hard++) {
            for (final easyBonus in [true, false]) {
              for (final medBonus in [true, false]) {
                for (final hardBonus in [true, false]) {
                  for (final dq in [false, true]) {
                    combinations += 1;
                    final res = CompetencyScoreCalculator.calculate(
                      easyCorrectCount: easy,
                      easyElapsedMs: easyBonus ? 509999 : 510000,
                      mediumCorrectCount: med,
                      mediumElapsedMs: medBonus ? 1529999 : 1530000,
                      hardCorrectCount: hard,
                      hardElapsedMs: hardBonus ? 2549999 : 2550000,
                      disqualified: dq,
                    );

                    if (dq) {
                      expect(res.finalScoreMilli, 0);
                      expect(res.appliedBonusMilli, 0);
                      expect(res.passed, isFalse);
                      continue;
                    }

                    final expBase = easy * 5000 + med * 7500 + hard * 30000;
                    final expElig = (easyBonus ? easy * 250 : 0) +
                        (medBonus ? med * 375 : 0) +
                        (hardBonus ? hard * 1500 : 0);
                    final expApplied = expBase >= 100000
                        ? 0
                        : (expElig < (100000 - expBase)
                            ? expElig
                            : (100000 - expBase));
                    final expFinal =
                        (expBase + expApplied) > 100000 ? 100000 : (expBase + expApplied);

                    expect(res.totalBaseScoreMilli, expBase);
                    expect(res.totalEligibleBonusMilli, expElig);
                    expect(res.appliedBonusMilli, expApplied);
                    expect(res.finalScoreMilli, expFinal);
                    expect(res.passed, expFinal >= 90000);
                  }
                }
              }
            }
          }
        }
      }
      expect(combinations, 720);
    });

    test('AssessmentAttemptHistory toJson/fromJson preserves actualScore 91.875 & all audit fields + legacy compatibility', () {
      final original = AssessmentAttemptHistory(
        id: 'att_100',
        sessionId: 'sess_xyz',
        modeLabel: 'Tes Kompeten (PT Contoh)',
        level: 6,
        score: 92,
        actualScore: 91.875,
        baseScore: 87.5,
        eligibleBonus: 4.375,
        appliedBonus: 4.375,
        passed: true,
        disqualified: false,
        pendingGrading: false,
        completedAt: DateTime.utc(2027, 1, 2, 10, 30),
        trackId: 'backend',
        jobApplicationId: 'app_1',
        companyName: 'PT Contoh',
        position: 'Backend Engineer',
        requirementsSnapshot: 'Node.js, PostgreSQL',
        configVersion: '2026-12-31.v2',
        items: const <AttemptQuestionFeedback>[],
      );

      final restored = AssessmentAttemptHistory.fromJson(original.toJson());
      expect(restored.sessionId, 'sess_xyz');
      expect(restored.actualScore, 91.875);
      expect(restored.baseScore, 87.5);
      expect(restored.eligibleBonus, 4.375);
      expect(restored.appliedBonus, 4.375);
      expect(restored.trackId, 'backend');
      expect(restored.jobApplicationId, 'app_1');
      expect(restored.companyName, 'PT Contoh');
      expect(restored.position, 'Backend Engineer');
      expect(restored.requirementsSnapshot, 'Node.js, PostgreSQL');
      expect(restored.pendingGrading, isFalse);
      expect(restored.configVersion, '2026-12-31.v2');

      // Backward compatibility: dokumen lama tanpa field baru tetap dapat dimuat
      final legacy = AssessmentAttemptHistory.fromJson({
        'id': 'att_legacy',
        'modeLabel': 'Tes Level 1',
        'level': 1,
        'score': 88,
        'passed': true,
        'completedAt': '2026-12-20T08:00:00.000Z',
        'items': const [],
      });
      expect(legacy.id, 'att_legacy');
      expect(legacy.score, 88);
      expect(legacy.jobApplicationId, isNull);
    });

    test('UTC Leap Year (2028-02-28 -> 2028-02-29 -> 2028-03-01) transitions accurately', () {
      final completedFeb28 = DateTime.utc(2028, 2, 28, 23, 55);
      final firstAvail =
          UtcDailyQuestEngine.computeFirstAvailableAtUtc(completedFeb28);
      expect(firstAvail, DateTime.utc(2028, 2, 29, 0, 0, 0));

      final onLeapDay = UtcDailyQuestEngine.evaluate(
        competencyPassed: true,
        interviewCompleted: true,
        competencyCompletedAtUtc: completedFeb28,
        interviewCompletedAtUtc: completedFeb28,
        persistedFirstAvailableAtUtc: firstAvail,
        completedUtcDateKeys: const <String>[],
        serverNowUtc: DateTime.utc(2028, 2, 29, 0, 0, 0),
      );
      expect(onLeapDay.isUnlocked, isTrue);
      expect(onLeapDay.todayUtcKey, '2028-02-29');

      final onMarch1 = UtcDailyQuestEngine.evaluate(
        competencyPassed: true,
        interviewCompleted: true,
        competencyCompletedAtUtc: completedFeb28,
        interviewCompletedAtUtc: completedFeb28,
        persistedFirstAvailableAtUtc: firstAvail,
        completedUtcDateKeys: const <String>['2028-02-29'],
        serverNowUtc: DateTime.utc(2028, 3, 1, 0, 0, 0),
      );
      expect(onMarch1.isUnlocked, isTrue);
      expect(onMarch1.isCompletedToday, isFalse);
      expect(onMarch1.missedUtcDays, 0);
      expect(onMarch1.todayUtcKey, '2028-03-01');
    });

    test('Riwayat wawancara independen per lowongan: wawancara B tidak menimpa transkrip A', () {
      final state = AppState();
      state.selectTrack(CareerTrack.backend);
      state.addApplication(
        const JobApplication(
          id: 'app_a',
          companyName: 'Perusahaan A',
          position: 'Laravel Dev',
          track: CareerTrack.backend,
          appliedAtLabel: 'Hari ini',
          status: ApplicationStatus.waiting,
          requirementsSummary: 'Laravel',
          competencyPassed: true,
          latestCompetencyScore: 92.0,
        ),
      );
      state.addApplication(
        const JobApplication(
          id: 'app_b',
          companyName: 'Perusahaan B',
          position: 'Go Dev',
          track: CareerTrack.backend,
          appliedAtLabel: 'Hari ini',
          status: ApplicationStatus.waiting,
          requirementsSummary: 'Golang',
          competencyPassed: true,
          latestCompetencyScore: 94.0,
        ),
      );

      state.saveInterviewEvaluation(
        const InterviewEvaluation(
          question: 'Q A',
          transcript: 'Transkrip khusus Perusahaan A',
          contentScore: 88,
          fluencyScore: 85,
          confidenceScore: 86,
          cameraFocusScore: 90,
          feedback: 'Bagus A',
          jobApplicationId: 'app_a',
        ),
        applicationId: 'app_a',
      );
      state.saveInterviewEvaluation(
        const InterviewEvaluation(
          question: 'Q B',
          transcript: 'Transkrip khusus Perusahaan B',
          contentScore: 90,
          fluencyScore: 89,
          confidenceScore: 88,
          cameraFocusScore: 91,
          feedback: 'Bagus B',
          jobApplicationId: 'app_b',
        ),
        applicationId: 'app_b',
      );

      expect(
        state.getLatestInterviewForApplication('app_a')?.transcript,
        'Transkrip khusus Perusahaan A',
      );
      expect(
        state.getLatestInterviewForApplication('app_b')?.transcript,
        'Transkrip khusus Perusahaan B',
      );
    });

    test('Cross-midnight Daily Quest: mulai 31 Des 23:55 UTC, selesai 1 Jan 00:05 UTC tetap tercatat untuk 31 Des dan 1 Jan tetap tersedia', () {
      final state = AppState();
      state.selectTrack(CareerTrack.frontend);
      state.addApplication(
        JobApplication(
          id: 'app_cm',
          companyName: 'PT Midnight',
          position: 'Frontend',
          track: CareerTrack.frontend,
          appliedAtLabel: 'Hari ini',
          status: ApplicationStatus.waiting,
          requirementsSummary: 'React',
          competencyPassed: true,
          latestCompetencyScore: 93.0,
          competencyCompletedAtUtc: DateTime.utc(2026, 12, 30, 10, 0),
          interviewCompleted: true,
          interviewCompletedAtUtc: DateTime.utc(2026, 12, 30, 12, 0),
          firstDailyQuestAvailableAtUtc: DateTime.utc(2026, 12, 31, 0, 0),
        ),
      );

      // Selesaikan assignment yang dimulai pada 31 Des 23:55 UTC
      state.completeDailyQuest(
        const Duration(minutes: 10),
        applicationId: 'app_cm',
        serverNowUtc: DateTime.utc(2026, 12, 31, 23, 55),
      );

      // Cek pada 1 Jan 2027 00:05 UTC -> assignment 1 Jan HARUS tetap belum selesai!
      final jan1Status = state.dailyQuestAvailabilityFor(
        applicationId: 'app_cm',
        serverNowUtc: DateTime.utc(2027, 1, 1, 0, 5),
      );
      expect(jan1Status.todayUtcKey, '2027-01-01');
      expect(jan1Status.isUnlocked, isTrue);
      expect(jan1Status.isCompletedToday, isFalse);
      expect(jan1Status.missedUtcDays, 0);
    });

    test('Adaptive Daily Quest topics, InterviewEvaluation serialization, deterministic retry attemptId, & signOut cache isolation', () {
      final state = AppState();
      state.selectTrack(CareerTrack.backend);
      state.addApplication(
        const JobApplication(
          id: 'app_iso',
          companyName: 'PT Isolasi',
          position: 'Backend Engineer',
          track: CareerTrack.backend,
          appliedAtLabel: 'Hari ini',
          status: ApplicationStatus.waiting,
          requirementsSummary: 'Node.js, PostgreSQL, Redis',
        ),
      );

      // 1. Adaptive weak/improved topics: topik yang sudah dikuasai otomatis keluar dari weakTopics!
      state.saveDailyQuestWeakTopics(
        'app_iso',
        const ['SQL Indexing', 'Redis Caching'],
      );
      expect(
        state.dailyQuestWeakTopicsFor('app_iso'),
        containsAll(const ['SQL Indexing', 'Redis Caching']),
      );
      state.saveDailyQuestWeakTopics(
        'app_iso',
        const ['Rate Limiting'],
        improvedTopics: const ['SQL Indexing'],
      );
      expect(
        state.dailyQuestWeakTopicsFor('app_iso'),
        isNot(contains('SQL Indexing')),
      );
      expect(
        state.dailyQuestWeakTopicsFor('app_iso'),
        containsAll(const ['Redis Caching', 'Rate Limiting']),
      );
      expect(
        state.dailyQuestImprovedTopicsFor('app_iso'),
        contains('SQL Indexing'),
      );

      // 2. InterviewEvaluation round-trip serialization
      final origEval = InterviewEvaluation(
        question: 'Q1-Q5',
        transcript: 'Transkrip lengkap',
        contentScore: 90,
        fluencyScore: 88,
        confidenceScore: 86,
        cameraFocusScore: 92,
        feedback: 'Sangat baik',
        strengths: const ['Struktur jelas'],
        weaknesses: const ['Perdalam caching'],
        jobApplicationId: 'app_iso',
        trackId: 'backend',
        sessionId: 'iv_1',
        competencySessionId: 'sess_comp_1',
        completedAtUtc: DateTime.utc(2027, 1, 1, 10, 0),
      );
      final restored = InterviewEvaluation.fromJson(origEval.toJson());
      expect(restored.jobApplicationId, 'app_iso');
      expect(restored.trackId, 'backend');
      expect(restored.sessionId, 'iv_1');
      expect(restored.competencySessionId, 'sess_comp_1');
      expect(restored.contentScore, 90);
      expect(restored.strengths, contains('Struktur jelas'));

      // 3. Pending grading -> retry sukses -> TEPAT 1 attempt (tidak duplikat!)
      state.recordAssessmentResult(
        const AssessmentResult(
          sessionId: 'sess_retry_1',
          level: 6,
          score: 0,
          actualScore: 0.0,
          passed: false,
          terminatedByViolation: false,
          records: <QuestionAnswerRecord>[],
          nextRecommendedDifficulty: QuestionDifficulty.medium,
          isFinalCompetencyExam: true,
          pendingGrading: true,
          jobApplicationId: 'app_iso',
          companyName: 'PT Isolasi',
        ),
      );
      expect(state.attemptHistory.length, 1);
      expect(state.attemptHistory.first.pendingGrading, isTrue);

      state.recordAssessmentResult(
        const AssessmentResult(
          sessionId: 'sess_retry_1',
          level: 6,
          score: 92,
          actualScore: 91.875,
          passed: true,
          terminatedByViolation: false,
          records: <QuestionAnswerRecord>[],
          nextRecommendedDifficulty: QuestionDifficulty.hard,
          isFinalCompetencyExam: true,
          pendingGrading: false,
          jobApplicationId: 'app_iso',
          companyName: 'PT Isolasi',
        ),
      );
      expect(state.attemptHistory.length, 1);
      expect(state.attemptHistory.first.pendingGrading, isFalse);
      expect(state.attemptHistory.first.passed, isTrue);

      // 4. Sign out membersihkan seluruh cache per-user (session aktif, weak topics, interviews)
      state.setActiveCompetencySession('app_iso', 'sess_active_99');
      state.saveInterviewEvaluation(origEval, applicationId: 'app_iso');
      expect(state.activeSessionIdForJob('app_iso'), 'sess_active_99');
      expect(state.getLatestInterviewForApplication('app_iso'), isNotNull);

      state.signOut();
      expect(state.activeSessionIdForJob('app_iso'), isNull);
      expect(state.dailyQuestWeakTopicsFor('app_iso'), isEmpty);
      expect(state.getLatestInterviewForApplication('app_iso'), isNull);
    });

    test('Wawancara PENDING_EVALUATION tidak membuka interviewCompleted/Daily Quest; retry EVALUATED baru membuka jadwal Daily Quest', () async {
      final state = AppState();
      state.selectTrack(CareerTrack.backend);
      state.addApplication(
        JobApplication(
          id: 'app_iv_pending',
          companyName: 'PT Wawancara',
          position: 'Backend Engineer',
          track: CareerTrack.backend,
          appliedAtLabel: 'Hari ini',
          status: ApplicationStatus.waiting,
          requirementsSummary: 'Go, PostgreSQL',
          competencyPassed: true,
          latestCompetencyScore: 94.0,
          competencyCompletedAtUtc: DateTime.utc(2027, 1, 1, 10, 0),
        ),
      );

      // 1. Evaluasi gagal -> PENDING_EVALUATION -> interviewCompleted HARUS tetap false & Daily Quest terkunci!
      await state.saveInterviewEvaluation(
        const InterviewEvaluation(
          question: 'Q1-Q5',
          transcript: 'Transkrip lengkap 5 jawaban',
          contentScore: 0,
          fluencyScore: 0,
          confidenceScore: 0,
          cameraFocusScore: 85,
          feedback: 'Evaluasi AI tertunda.',
          isMeasurementIncomplete: true,
          evaluationStatus: 'PENDING_EVALUATION',
          jobApplicationId: 'app_iv_pending',
        ),
        applicationId: 'app_iv_pending',
        serverNowUtc: DateTime.utc(2027, 1, 1, 12, 0),
      );

      final appAfterFail = state.applicationById('app_iv_pending')!;
      expect(appAfterFail.interviewCompleted, isFalse);
      expect(appAfterFail.firstDailyQuestAvailableAtUtc, isNull);
      // Transkrip tetap tersimpan untuk retry tanpa mengulang wawancara
      expect(
        state.getLatestInterviewForApplication('app_iv_pending')?.transcript,
        'Transkrip lengkap 5 jawaban',
      );
      expect(
        state.getLatestInterviewForApplication('app_iv_pending')?.isOfficiallyEvaluated,
        isFalse,
      );

      // 2. Retry evaluasi berhasil -> EVALUATED -> interviewCompleted jadi true & Daily Quest terbuka 00.00 UTC besok!
      await state.saveInterviewEvaluation(
        const InterviewEvaluation(
          question: 'Q1-Q5',
          transcript: 'Transkrip lengkap 5 jawaban',
          contentScore: 88,
          fluencyScore: 86,
          confidenceScore: 85,
          cameraFocusScore: 85,
          feedback: 'Jawaban terstruktur dengan baik.',
          isMeasurementIncomplete: false,
          evaluationStatus: 'EVALUATED',
          jobApplicationId: 'app_iv_pending',
        ),
        applicationId: 'app_iv_pending',
        serverNowUtc: DateTime.utc(2027, 1, 1, 13, 0),
      );

      final appAfterSuccess = state.applicationById('app_iv_pending')!;
      expect(appAfterSuccess.interviewCompleted, isTrue);
      expect(
        appAfterSuccess.firstDailyQuestAvailableAtUtc,
        DateTime.utc(2027, 1, 2, 0, 0),
      );

      // 3. completeDailyQuest idempoten: panggilan kedua di tanggal UTC sama tidak menggandakan entri!
      await state.completeDailyQuest(
        const Duration(minutes: 5),
        applicationId: 'app_iv_pending',
        serverNowUtc: DateTime.utc(2027, 1, 2, 1, 0),
      );
      await state.completeDailyQuest(
        const Duration(minutes: 7),
        applicationId: 'app_iv_pending',
        serverNowUtc: DateTime.utc(2027, 1, 2, 2, 0),
      );
      expect(
        state.applicationById('app_iv_pending')!.dailyQuestCompletedDatesUtc,
        equals(const ['2027-01-02']),
      );
    });
  });
}
