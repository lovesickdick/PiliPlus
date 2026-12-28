// 评论保存·多选交互状态
// 与批量举报多选完全独立：不启动 CommentReportService、不显示举报状态条。
// 选中项直接保存完整 ReplyInfo（按勾选顺序），供「保存评论图片」使用。
// 作用域栈与 CommentReportSelection 对齐：进入新页面从空白多选态开始，退出后恢复上一层，
// 避免全局单例互相覆盖或 dispose 误关其它页面的多选。

import 'dart:async';

import 'package:PiliPlus/grpc/bilibili/main/community/reply/v1.pb.dart'
    show ReplyInfo;
import 'package:PiliPlus/services/comment_report/comment_report_selection.dart';
import 'package:flutter/foundation.dart';

class _CommentSaveSelectionScope {
  _CommentSaveSelectionScope({this.owner});

  final Object? owner;
  bool multiSelectMode = false;
  final Map<String, ReplyInfo> selected = <String, ReplyInfo>{};
}

class CommentSaveSelection extends ChangeNotifier {
  CommentSaveSelection._();

  static final CommentSaveSelection instance = CommentSaveSelection._();

  final List<_CommentSaveSelectionScope> _scopes =
      <_CommentSaveSelectionScope>[];
  bool _notifyScheduled = false;

  _CommentSaveSelectionScope? get _activeScope =>
      _scopes.isEmpty ? null : _scopes.last;

  _CommentSaveSelectionScope _ensureActiveScope() {
    if (_scopes.isEmpty) {
      _scopes.add(_CommentSaveSelectionScope());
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
    _scopes.add(_CommentSaveSelectionScope(owner: scope));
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

  /// 按用户勾选顺序返回完整评论列表
  List<ReplyInfo> get selectedReplies =>
      _activeScope?.selected.values.toList(growable: false) ??
      const <ReplyInfo>[];

  static String keyOf(ReplyInfo item) =>
      '${item.oid.toInt()}:${item.type.toInt()}:${item.id.toInt()}';

  bool isSelected(ReplyInfo item) =>
      _activeScope?.selected.containsKey(keyOf(item)) ?? false;

  void setMultiSelectMode(bool value) {
    final scope = _activeScope;
    if (scope != null && scope.multiSelectMode == value) return;
    final target = scope ?? _ensureActiveScope();
    target.multiSelectMode = value;
    if (!value) {
      target.selected.clear();
    } else {
      // 与举报多选互斥：进入保存多选时退出举报多选，避免两套勾选 UI 叠加
      final report = CommentReportSelection.instance;
      if (report.multiSelectMode) report.setMultiSelectMode(false);
    }
    notifyListeners();
  }

  void toggleMultiSelectMode() => setMultiSelectMode(!multiSelectMode);

  void toggleItem(ReplyInfo item) {
    final scope = _ensureActiveScope();
    final key = keyOf(item);
    if (scope.selected.containsKey(key)) {
      scope.selected.remove(key);
    } else {
      scope.selected[key] = item;
    }
    notifyListeners();
  }

  void clearSelection() {
    final scope = _activeScope;
    if (scope == null || scope.selected.isEmpty) return;
    scope.selected.clear();
    notifyListeners();
  }
}
