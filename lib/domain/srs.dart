/// Spaced repetition for the wrong-question book.
///
/// Scheme (one consistent rule, tested in test/domain_test.dart):
///
/// * Stages run 0..4. Stage 4 means "graduated" — no more reviews.
/// * A wrong answer resets to stage 0 and schedules a review in
///   1 day ([kSrsIntervalsDays]`[0]`).
/// * A correct answer at stage `s` moves to stage `min(s + 1, 4)`.
///   If the new stage is 4 the exercise has graduated and
///   [SrsState.nextReview] is null. Otherwise the next review is
///   scheduled `kSrsIntervalsDays[newStage - 1]` days from now, i.e.
///   reaching stage 1 → +1 day, stage 2 → +3 days, stage 3 → +7 days.
///   (The 14-day entry is the interval a stage-3 exercise would have
///   waited before its graduating review under a "wait, then prove
///   it" reading; with the rule above the longest wait actually
///   scheduled is 7 days. The constant keeps all four intervals so
///   the schedule can be retuned in one place.)
/// * Times are exact (`now + Duration(days: n)`), not date-only, so
///   "due" comparisons are simple and timezone-safe. Callers that
///   display a date can format [SrsState.nextReview] themselves.
const List<int> kSrsIntervalsDays = <int>[1, 3, 7, 14];

/// The SRS state after an answer: current [stage] and when the
/// exercise should be reviewed again (null = graduated / not queued).
class SrsState {
  final int stage;
  final DateTime? nextReview;
  const SrsState(this.stage, this.nextReview);

  @override
  String toString() => 'SrsState(stage: $stage, nextReview: $nextReview)';
}

/// State after a wrong answer: back to stage 0, review tomorrow.
SrsState srsAfterWrong(DateTime now) {
  return SrsState(0, now.add(Duration(days: kSrsIntervalsDays[0])));
}

/// State after a correct answer from [currentStage] (clamped to
/// 0..4). See the scheme documented at the top of this file.
SrsState srsAfterCorrect(int currentStage, DateTime now) {
  final int clamped =
      currentStage < 0 ? 0 : (currentStage > 4 ? 4 : currentStage);
  final int newStage = clamped + 1 > 4 ? 4 : clamped + 1;
  if (newStage >= 4) {
    return const SrsState(4, null);
  }
  return SrsState(
    newStage,
    now.add(Duration(days: kSrsIntervalsDays[newStage - 1])),
  );
}

/// Whether a review scheduled for [nextReview] is due at [now].
/// A null [nextReview] (graduated / never queued) is never due.
bool isDue(DateTime? nextReview, DateTime now) {
  if (nextReview == null) return false;
  return !nextReview.isAfter(now);
}
