/// 复习计划数据模型（对应 review_schedule 表，SM-2 算法）
class ReviewModel {
  final int wordId; // 关联 vocabulary.id
  final double easinessFactor; // 轻松因子（EF），默认 2.5
  final int intervalDays; // 当前复习间隔（天）
  final int repetitions; // 连续正确回答次数
  final int nextReviewDate; // 下次复习时间（毫秒时间戳）
  final int lastReviewDate; // 上次复习时间（毫秒时间戳）

  const ReviewModel({
    required this.wordId,
    this.easinessFactor = 2.5,
    this.intervalDays = 0,
    this.repetitions = 0,
    this.nextReviewDate = 0,
    this.lastReviewDate = 0,
  });

  factory ReviewModel.fromMap(Map<String, dynamic> map) {
    return ReviewModel(
      wordId: map['word_id'] as int,
      easinessFactor: (map['easiness_factor'] as num?)?.toDouble() ?? 2.5,
      intervalDays: (map['interval_days'] as int?) ?? 0,
      repetitions: (map['repetitions'] as int?) ?? 0,
      nextReviewDate: (map['next_review_date'] as int?) ?? 0,
      lastReviewDate: (map['last_review_date'] as int?) ?? 0,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'word_id': wordId,
      'easiness_factor': easinessFactor,
      'interval_days': intervalDays,
      'repetitions': repetitions,
      'next_review_date': nextReviewDate,
      'last_review_date': lastReviewDate,
    };
  }

  /// 是否已逾期（超过计划复习时间）
  bool get isOverdue {
    if (nextReviewDate == 0) return false;
    return DateTime.now().millisecondsSinceEpoch > nextReviewDate;
  }

  /// 待复习天数（负值表示逾期天数）
  int get daysUntilNext {
    if (nextReviewDate == 0) return 0;
    final now = DateTime.now();
    final next = DateTime.fromMillisecondsSinceEpoch(nextReviewDate);
    return next.difference(now).inDays;
  }

  @override
  String toString() =>
      'Review(wordId=$wordId, EF=$easinessFactor, '
      'interval=$intervalDays days, reps=$repetitions)';
}
