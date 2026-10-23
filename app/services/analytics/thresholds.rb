module Analytics
  # Every threshold used to flag items in the analytics screens. Documented in docs/api/analytics.md.
  module Thresholds
    # An item needs at least this many attempts (or examinees for per-examinee flags) before it can be flagged.
    MIN_SAMPLE = 5
    # Share of the weakest items (by accuracy) flagged `weak: true`: ceil(25% of the eligible items).
    WEAK_FRACTION = 0.25
    # Upper/lower group size for the discrimination index: round(27% of examinees), at least 1.
    DISCRIMINATION_GROUP = 0.27
    # most_skipped: skipped / examinees >= 40%.
    MOST_SKIPPED_RATE = 0.40
    # most_wrong: wrong answers / attempts >= 60%.
    MOST_WRONG_RATE = 0.60
    # negative_discrimination: discrimination index below this value.
    NEGATIVE_DISCRIMINATION = 0.0
    # Student report: chapters/topics need this many attempted questions before they are rated.
    STUDENT_MIN_SAMPLE = 3
    STUDENT_WEAK_BELOW = 40.0
    STUDENT_STRONG_FROM = 70.0
  end
end
