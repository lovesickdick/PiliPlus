// 评论批量举报·举报理由选择器（内联展开，不依赖 Navigator）
// 状态条挂在 MaterialApp.builder（Navigator 之上），DropdownButton 依赖 Navigator.of 弹菜单会失败；
// 这里改为组件内 StatefulWidget 展开/收起列表，任何位置都能点开并选择。

import 'package:PiliPlus/utils/comment_report_reason.dart';
import 'package:material_ui/material_ui.dart';

class CommentReportReasonPicker extends StatefulWidget {
  const CommentReportReasonPicker({
    super.key,
    required this.reasonType,
    required this.onChanged,
  });

  final int? reasonType;
  final ValueChanged<int> onChanged;

  @override
  State<CommentReportReasonPicker> createState() =>
      _CommentReportReasonPickerState();
}

class _CommentReportReasonPickerState
    extends State<CommentReportReasonPicker> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    final groups = CommentReportReasons.groups;
    final all = CommentReportReasons.all;
    final current = widget.reasonType != null ? all[widget.reasonType] : null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => setState(() => _expanded = !_expanded),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    current == null ? '选择举报理由' : '举报理由：$current',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: colorScheme.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Icon(
                  _expanded ? Icons.arrow_drop_up : Icons.arrow_drop_down,
                  size: 20,
                  color: colorScheme.primary,
                ),
              ],
            ),
          ),
        ),
        if (_expanded)
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 220),
            child: Container(
              decoration: BoxDecoration(
                color: colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(8),
              ),
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final group in groups.entries) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(10, 6, 10, 2),
                        child: Text(
                          group.key,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      for (final entry in group.value.entries)
                        InkWell(
                          onTap: () {
                            setState(() => _expanded = false);
                            widget.onChanged(entry.key);
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 7,
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    entry.value,
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: colorScheme.onSurface,
                                      fontWeight: entry.key == widget.reasonType
                                          ? FontWeight.w700
                                          : FontWeight.w400,
                                    ),
                                  ),
                                ),
                                if (entry.key == widget.reasonType)
                                  Icon(
                                    Icons.check,
                                    size: 16,
                                    color: colorScheme.primary,
                                  ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}
