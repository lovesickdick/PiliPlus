// 评论批量举报·已加载评论注册表
// 记录当前已加载（主评论 + 子回复）的评论项，供“一键举报黑”即时扫描同一用户的全部评论并勾选入队。
// 纯数据登记，不触发任何通知，可在 build 阶段安全调用。

import 'package:PiliPlus/models/comment_report/comment_report_models.dart';

class CommentReportLoadedRegistry {
  CommentReportLoadedRegistry._();

  static final CommentReportLoadedRegistry instance =
      CommentReportLoadedRegistry._();

  static const int _maxEntries = 4000;

  final Map<String, CommentReportItem> _items = <String, CommentReportItem>{};

  static String _keyOf(CommentReportItem item) =>
      '${item.oid}:${item.type}:${item.rpid}';

  void register(CommentReportItem item) {
    if (item.rpid <= 0 || item.oid <= 0 || item.type <= 0 || item.mid <= 0) {
      return;
    }
    final key = _keyOf(item);
    // 重新插入到末尾，保持最近加载的评论优先保留
    _items.remove(key);
    _items[key] = item;
    if (_items.length > _maxEntries) {
      _items.remove(_items.keys.first);
    }
  }

  void registerAll(Iterable<CommentReportItem> items) {
    for (final item in items) {
      register(item);
    }
  }

  List<CommentReportItem> itemsOfMid(int mid) {
    if (mid <= 0) return const <CommentReportItem>[];
    return _items.values
        .where((e) => e.mid == mid)
        .toList(growable: false);
  }

  List<CommentReportItem> itemsOfMids(Iterable<int> mids) {
    final set = mids.where((e) => e > 0).toSet();
    if (set.isEmpty) return const <CommentReportItem>[];
    return _items.values
        .where((e) => set.contains(e.mid))
        .toList(growable: false);
  }

  int get size => _items.length;

  void clear() => _items.clear();
}
