class DailyTaskData {
  const DailyTaskData({
    this.coinCount = 0,
    this.watched = false,
    this.shared = false,
  });

  /// B站每日投币经验上限为 50，对应 5 枚硬币。
  static const int coinTarget = 5;
  static const int expPerCoin = 10;

  static bool parseBool(Object? value) => switch (value) {
    true => true,
    1 => true,
    1.0 => true,
    '1' => true,
    'true' => true,
    _ => false,
  };

  static num parseNum(Object? value) {
    if (value is num) return value;
    if (value is String) return num.tryParse(value) ?? 0;
    return 0;
  }

  static int parseCode(Object? value) {
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value) ?? -1;
    return -1;
  }

  final int coinCount;
  final bool watched;
  final bool shared;

  double get coinProgress =>
      (coinCount.clamp(0, coinTarget) / coinTarget).toDouble();

  bool get isCoinDone => coinCount >= coinTarget;

  bool get isAllDone => isCoinDone && watched && shared;

  factory DailyTaskData.fromRewardJson(
    Map<String, dynamic> rewardJson, {
    num? coinExp,
  }) {
    final rewardExp = parseNum(rewardJson['coins']);
    final exp = coinExp == null ? rewardExp : parseNum(coinExp);
    final rawCoinCount = (exp / expPerCoin).floor();
    final coinCount = rawCoinCount > coinTarget
        ? coinTarget
        : (rawCoinCount < 0 ? 0 : rawCoinCount);
    return DailyTaskData(
      coinCount: coinCount,
      watched: parseBool(rewardJson['watch']),
      shared: parseBool(rewardJson['share']),
    );
  }
}
