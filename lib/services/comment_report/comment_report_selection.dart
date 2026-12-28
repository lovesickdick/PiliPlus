// 评论批量举报·多选交互状态
// 多选模式开关 + 已选评论集合（按 oid:type:rpid 去重，存完整队列项快照供批量操作使用）。
// 多页面（视频评论区 / 评论详情页 / 详情页内弹出的对话面板）各自登记独立作用域，
// 栈顶作用域生效：进入新页面从空白多选态开始，退出后恢复上一层页面的多选态，
// 避免全局单例互相覆盖或 dispose 误关其它页面的多选。

import 'dart:async';

import 'package:PiliPlus/models/comment_report/comment_report_models.dart';
import 'package:PiliPlus/services/comment_report/comment_report_service.dart';
import 'package:PiliPlus/services/comment_save/comment_save_selection.dart';
import 'package:flutter/foundation.dart';

class _CommentReportSelectionScope {
  _CommentReportSelectionScope({this.owner});

  final Object? owner;
  bool multiSelectMode = false;
  final Map<String, CommentReportItem> selected = <String, CommentReportItem>{};
}

class CommentReportSelection extends ChangeNotifier {
  CommentReportSelection._();

  static final CommentReportSelection instance = CommentReportSelection._();

  final List<_CommentReportSelectionScope> _scopes = <_CommentReportSelectionScope>[];
  bool _notifyScheduled = false;

  _CommentReportSelectionScope? get _activeScope =>
      _scopes.isEmpty ? null : _scopes.last;

  _CommentReportSelectionScope _ensureActiveScope() {
    if (_scopes.isEmpty) {
      _scopes.add(_CommentReportSelectionScope());
    }
    return _scopes.last;
  }

  /// 通知延后到微任务，避免在页面 initState / dispose 期间同步 notify 触发 setState
  void _notifyLater() {
    if (_notifyScheduled) return;
    _notifyScheduled = true;
    scheduleMicrotask(() {
      _notifyScheduled = false;
      notifyListeners();
    });
  }

  /// 页面进入时登记独立作用域
  void enterScope(Object scope) {
    if (_scopes.any((e) => identical(e.owner, scope))) return;
    _scopes.add(_CommentReportSelectionScope(owner: scope));
    _notifyLater();
  }

  /// 页面销毁时退出作用域，自动恢复上一层页面的多选状态
  void leaveScope(Object scope) {
    final index = _scopes.indexWhere((e) => identical(e.owner, scope));
    if (index < 0) return;
    _scopes.removeAt(index);
    _notifyLater();
  }

  bool get multiSelectMode => _activeScope?.multiSelectMode ?? false;
  int get selectedCount => _activeScope?.selected.length ?? 0;
  bool get hasSelection => (_activeScope?.selected.isNotEmpty ?? false);
  List<CommentReportItem> get selectedItems =>
      _activeScope?.selected.values.toList(growable: false) ??
      const <CommentReportItem>[];

  static String keyOf(CommentReportItem item) =>
      '${item.oid}:${item.type}:${item.rpid}';

  static String keyOfIds(int rpid, int oid, int type) =>
      '$oid:$type:$rpid';

  bool isSelected(CommentReportItem item) =>
      _activeScope?.selected.containsKey(keyOf(item)) ?? false;

  bool isSelectedIds(int rpid, int oid, int type) =>
      _activeScope?.selected.containsKey(keyOfIds(rpid, oid, type)) ?? false;

  void setMultiSelectMode(bool value) {
    final scope = _activeScope;
    if (scope != null && scope.multiSelectMode == value) return;
    final target = scope ?? _ensureActiveScope();
    target.multiSelectMode = value;
    if (!value) {
      target.selected.clear();
    } else {
      // 与保存多选互斥：进入举报多选时退出保存多选，避免两套勾选 UI 叠加
      CommentSaveSelection.instance.setMultiSelectMode(false);
    }
    // 多选模式即举报入口：进入多选自动开启举报（底部状态条随之显示），退出多选自动停止
    final service = CommentReportService.instance;
    if (value) {
      if (!service.isRunning) service.start();
    } else if (service.isRunning) {
      service.stop();
    }
    notifyListeners();
  }

  void toggleMultiSelectMode() => setMultiSelectMode(!multiSelectMode);

  void toggleItem(CommentReportItem item) {
    final scope = _ensureActiveScope();
    final key = keyOf(item);
    if (scope.selected.containsKey(key)) {
      scope.selected.remove(key);
    } else {
      scope.selected[key] = item;
    }
    notifyListeners();
  }

  void selectItems(Iterable<CommentReportItem> items) {
    final scope = _ensureActiveScope();
    var changed = false;
    for (final item in items) {
      if (item.rpid <= 0 || item.oid <= 0 || item.type <= 0) continue;
      final key = keyOf(item);
      if (scope.selected.containsKey(key)) continue;
      scope.selected[key] = item;
      changed = true;
    }
    if (changed) notifyListeners();
  }

  void clearSelection() {
    final scope = _activeScope;
    if (scope == null || scope.selected.isEmpty) return;
    scope.selected.clear();
    notifyListeners();
  }
}
