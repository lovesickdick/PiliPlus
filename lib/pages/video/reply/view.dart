import 'package:PiliPlus/common/skeleton/video_reply.dart';
import 'package:PiliPlus/common/sliver_single_child_delegate.dart';
import 'package:PiliPlus/common/style.dart';
import 'package:PiliPlus/common/widgets/flutter/refresh_indicator.dart';
import 'package:PiliPlus/common/widgets/loading_widget/http_error.dart';
import 'package:PiliPlus/common/widgets/reply_wallpaper.dart';
import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/common/widgets/sliver/sliver_floating_header.dart';
import 'package:PiliPlus/grpc/bilibili/main/community/reply/v1.pb.dart'
    show ReplyInfo, MainListReply;
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/pages/common/fab_mixin.dart';
import 'package:PiliPlus/pages/common/reply/auto_reply_controller.dart';
import 'package:PiliPlus/pages/common/reply/reply_footer_mixin.dart';
import 'package:PiliPlus/pages/common/reply/vote/reply_vote_item.dart';
import 'package:PiliPlus/pages/video/reply/controller.dart';
import 'package:PiliPlus/pages/video/reply/widgets/comment_report_action_bar.dart';
import 'package:PiliPlus/pages/video/reply/widgets/reply_item_grpc.dart';
import 'package:PiliPlus/services/comment_report/comment_report_selection.dart';
import 'package:PiliPlus/utils/comment_report_utils.dart';
import 'package:PiliPlus/utils/feed_back.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

class VideoReplyPanel extends StatefulWidget {
  const VideoReplyPanel({
    super.key,
    this.replyLevel = 1,
    required this.heroTag,
    required this.isNested,
  });

  final int replyLevel;
  final String heroTag;
  final bool isNested;

  @override
  State<VideoReplyPanel> createState() => _VideoReplyPanelState();
}

class _VideoReplyPanelState extends State<VideoReplyPanel>
    with
        AutomaticKeepAliveClientMixin,
        SingleTickerProviderStateMixin,
        BaseFabMixin,
        FabMixin,
        ReplyFooterMixin<VideoReplyPanel, MainListReply> {
  @override
  late ColorScheme colorScheme;
  @override
  late VideoReplyController controller;

  /// 刷置顶自动控制器（本页注册，离开销毁）
  late AutoReplyController autoReplyCtr;
  String get autoReplyTag => 'autoReply_$heroTag';

  /// 多选状态作用域（本页独立，避免与评论详情页/对话面板互相覆盖）
  final Object _reportSelectionScope = Object();

  String get heroTag => widget.heroTag;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    CommentReportSelection.instance.enterScope(_reportSelectionScope);
    controller = Get.find<VideoReplyController>(tag: heroTag);
    if (controller.loadingState.value is Loading) {
      controller.queryData();
    }
    if (!Get.isRegistered<AutoReplyController>(tag: autoReplyTag)) {
      Get.put(
        AutoReplyController(
          oid: controller.oid,
          replyType: controller.replyType,
        ),
        tag: autoReplyTag,
      );
    }
    autoReplyCtr = Get.find<AutoReplyController>(tag: autoReplyTag);
  }

  @override
  void dispose() {
    Get.delete<AutoReplyController>(tag: autoReplyTag);
    // 退出本页多选作用域，通知延后到微任务，避免卸载期间同步 notify 触发 setState
    CommentReportSelection.instance.leaveScope(_reportSelectionScope);
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    controller.didChangeDependencies(context);
    colorScheme = ColorScheme.of(context);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return fabAnimWrapper(
      child: refreshIndicator(
        onRefresh: controller.onRefresh,
        isClampingScrollPhysics: widget.isNested,
        child: ScaffoldLayout(
          body: Stack(
            children: [
              const ReplyWallpaper(),
              CustomScrollView(
                controller: widget.isNested ? null : controller.scrollController,
            physics: const AlwaysScrollableScrollPhysics(),
            key: const PageStorageKey(_VideoReplyPanelState),
            slivers: [
              SliverFloatingHeaderWidget(
                backgroundColor: colorScheme.surface.withValues(alpha: 0),
                child: Padding(
                  padding: const .fromLTRB(12, 2.5, 6, 2.5),
                  child: Obx(() {
                    final sortType = controller.sortType.value;
                    return Row(
                      mainAxisAlignment: .spaceBetween,
                      children: [
                        Text(
                          sortType.desc,
                          style: const TextStyle(fontSize: 13),
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Obx(() => autoReplyCtr.running.value
                                ? IconButton(
                                    tooltip: '刷置顶运行中：${autoReplyCtr.status.value}',
                                    onPressed: autoReplyCtr.toggle,
                                    icon: const Icon(
                                      Icons.stop_circle_outlined,
                                      size: 18,
                                    ),
                                    color: colorScheme.secondary,
                                  )
                                : IconButton(
                                    tooltip: '刷置顶自动（点击启动）',
                                    onPressed: autoReplyCtr.toggle,
                                    icon: const Icon(
                                      Icons.push_pin_outlined,
                                      size: 18,
                                    ),
                                    color: colorScheme.secondary,
                                  )),
                            AnimatedBuilder(
                              animation: CommentReportSelection.instance,
                              builder: (context, _) {
                                final selection =
                                    CommentReportSelection.instance;
                                final on = selection.multiSelectMode;
                                final color = on
                                    ? colorScheme.primary
                                    : colorScheme.secondary;
                                return TextButton.icon(
                                  style: Style.buttonStyle,
                                  onPressed: selection.toggleMultiSelectMode,
                                  icon: Icon(
                                    on
                                        ? Icons.check_circle
                                        : Icons.check_circle_outline,
                                    size: 16,
                                    color: color,
                                  ),
                                  label: Text(
                                    on ? '退出多选' : '多选',
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: color,
                                    ),
                                  ),
                                );
                              },
                            ),
                            TextButton.icon(
                              style: Style.buttonStyle,
                              onPressed: controller.queryBySort,
                              icon: Icon(
                                Icons.sort,
                                size: 16,
                                color: colorScheme.secondary,
                              ),
                              label: Text(
                                sortType.descShort,
                                style: TextStyle(
                                  fontSize: 13,
                                  color: colorScheme.secondary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    );
                  }),
                ),
              ),
              Obx(() => _buildBody(controller.loadingState.value)),
              // 多选模式底部操作条会遮挡列表末尾，补一段底部留白让最后一条可滚出
              AnimatedBuilder(
                animation: CommentReportSelection.instance,
                builder: (context, _) =>
                    CommentReportSelection.instance.multiSelectMode
                    ? const SliverToBoxAdapter(child: SizedBox(height: 140))
                    : const SliverToBoxAdapter(child: SizedBox.shrink()),
              ),
              ],
            ),
            Obx(() {
              if (!AutoReplyController.showStatusBar.value) {
                return const SizedBox.shrink();
              }
              final running = autoReplyCtr.running.value;
              return Positioned(
                left: 12,
                bottom: 12 + padding.bottom,
                child: _buildAutoStatusBar(running, colorScheme),
              );
            }),
            const Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: CommentReportActionBar(),
            ),
          ],
        ),
        fab: AnimatedBuilder(
            animation: CommentReportSelection.instance,
            builder: (context, _) {
              // 多选模式隐藏发表评论 FAB，避免遮挡底部批量操作条按钮
              if (CommentReportSelection.instance.multiSelectMode) {
                return const SizedBox.shrink();
              }
              return SlideTransition(
                position: fabAnimation,
                child: Padding(
                  padding: .only(
                    right: kFloatingActionButtonMargin,
                    bottom: kFloatingActionButtonMargin + padding.bottom,
                  ),
                  child: FloatingActionButton(
                    heroTag: null,
                    onPressed: () {
                      feedBack();
                      controller.onReply(
                        null,
                        oid: controller.videoCtr.aid,
                        replyType: controller.replyType,
                        mentionItem: controller.mentionItem,
                      );
                    },
                    tooltip: '发表评论',
                    child: const Icon(Icons.reply),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  /// 竞评状态栏（评论区下方左侧浮层）
  Widget _buildAutoStatusBar(bool running, ColorScheme colorScheme) {
    return Material(
      color: colorScheme.surface.withValues(alpha: 0.92),
      borderRadius: BorderRadius.circular(10),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 300),
        padding: const .symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          border: Border.all(color: colorScheme.outlineVariant),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              running ? Icons.play_circle_filled : Icons.pause_circle_outlined,
              size: 18,
              color: running ? colorScheme.primary : colorScheme.outline,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Obx(() => Text(
                '${autoReplyCtr.modeLabel.value} ${autoReplyCtr.round.value}轮 · ${autoReplyCtr.status.value}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: colorScheme.onSurface),
              )),
            ),
            const SizedBox(width: 4),
            SizedBox(
              height: 30,
              child: FilledButton(
                onPressed: autoReplyCtr.toggle,
                style: FilledButton.styleFrom(
                  padding: const .symmetric(horizontal: 10),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: Text(running ? '暂停' : '开启'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(LoadingState<List<ReplyInfo>?> loadingState) {
    switch (loadingState) {
      case Loading():
        return const SliverPrototypeExtentList(
          prototypeItem: VideoReplySkeleton(),
          delegate: SliverSingleChildDelegate(
            count: 5,
            child: VideoReplySkeleton(),
          ),
        );
      case Success(:final response):
        if (response != null && response.isNotEmpty) {
          for (final item in response) {
            commentReportRegisterReplyTree(item);
          }
          var count = response.length + 1;
          final voteCard = controller.voteCard;
          final hasVote = voteCard != null;
          if (hasVote) {
            count++;
          }
          return SliverList.builder(
            itemBuilder: (context, index) {
              if (hasVote) {
                if (index == 0) {
                  return buildVoteCard(context, colorScheme, voteCard);
                } else {
                  index--;
                }
              }
              if (index == response.length) {
                return buildFooter();
              } else {
                final item = response[index];
                final child = ReplyItemGrpc(
                  replyItem: item,
                  replyLevel: widget.replyLevel,
                  replyReply: controller.replyReply,
                  onReply: controller.onReply,
                  onReplyVideo: controller.onReplyVideoRoot,
                  onDelete: (item, subIndex) =>
                      controller.onRemove(index, item, subIndex),
                  upMid: controller.upMid,
                  getTag: () => heroTag,
                  onCheckReply: controller.onCheckReply,
                  onToggleTop: (item) => controller.onToggleTop(
                    item,
                    index,
                    controller.videoCtr.aid,
                    controller.replyType,
                  ),
                );
                if (item.id == controller.targetRootRpId) {
                  return controller.colorAnimWrapper(
                    colorScheme,
                    child,
                  );
                }
                return child;
              }
            },
            itemCount: count,
          );
        }

        final child = emptyWidget();
        if (controller.voteCard case final voteCard?) {
          return SliverMainAxisGroup(
            slivers: [
              SliverToBoxAdapter(
                child: buildVoteCard(context, colorScheme, voteCard),
              ),
              child,
            ],
          );
        }
        return child;
      case Error(:final errMsg):
        return HttpError(
          errMsg: errMsg,
          onReload: controller.onReload,
        );
    }
  }
}
