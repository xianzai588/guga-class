import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../ios.dart';
import 'glass.dart';

class UserMessage extends StatefulWidget {
  const UserMessage({
    super.key,
    required this.text,
    required this.sentAt,
    required this.onEdit,
  });

  final String text;
  final int? sentAt;
  final VoidCallback? onEdit;

  @override
  State<UserMessage> createState() => _UserMessageState();
}

class _UserMessageState extends State<UserMessage> {
  Timer? _copied;

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.text));
    if (!mounted) return;
    _copied?.cancel();
    setState(() {
      _copied = Timer(const Duration(milliseconds: 1500), () {
        setState(() => _copied = null);
      });
    });
  }

  @override
  void dispose() {
    _copied?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ios = IosColors.of(context);
    final time = widget.sentAt;
    final color = ios.dark ? ios.secondary : const Color(0xff73767b);
    final action = IconButton.styleFrom(
      foregroundColor: color,
      disabledForegroundColor: color.withValues(alpha: .4),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
      fixedSize: const Size.square(36),
      minimumSize: const Size.square(36),
      padding: EdgeInsets.zero,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Container(
          margin: const EdgeInsets.only(left: 48),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          decoration: BoxDecoration(
            color: ios.dark ? const Color(0xff2c2d30) : const Color(0xfff2f2f2),
            borderRadius: BorderRadius.circular(23),
          ),
          child: SelectableText(
            widget.text,
            style: const TextStyle(fontSize: 16, height: 1.45),
          ),
        ),
        TooltipTheme(
          data: TooltipThemeData(
            preferBelow: false,
            verticalOffset: 18,
            decoration: const ShapeDecoration(
              color: Color(0xff1d1e20),
              shape: StadiumBorder(),
            ),
            textStyle: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: Colors.white,
              fontSize: 13,
            ),
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (time != null) ...[
                Text(
                  MaterialLocalizations.of(context).formatTimeOfDay(
                    TimeOfDay.fromDateTime(
                      DateTime.fromMillisecondsSinceEpoch(time),
                    ),
                    alwaysUse24HourFormat: true,
                  ),
                  style: TextStyle(fontSize: 12, color: color),
                ),
                const SizedBox(width: 6),
              ],
              IconButton(
                tooltip: _copied == null ? '复制消息' : '已复制',
                style: action,
                onPressed: _copy,
                icon: _copied == null
                    ? const AiIcon(AiIcons.copy, size: 17)
                    : const Icon(Icons.check_rounded, size: 18),
              ),
              IconButton(
                tooltip: '编辑消息',
                style: action,
                onPressed: widget.onEdit,
                icon: const AiIcon(AiIcons.pencil, size: 17),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

Future<String?> editMessageDialog(
  BuildContext context, {
  required String original,
  required bool temporary,
  required bool hasImages,
  bool inPlace = false,
}) {
  var text = original;
  return showDialog<String>(
    context: context,
    builder: (context) {
      final ios = IosColors.of(context);
      final ink = Theme.of(context).colorScheme.onSurface;
      return Dialog(
        backgroundColor: ios.cell,
        insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(18),
            child: StatefulBuilder(
              builder: (context, update) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    '编辑消息',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    initialValue: original,
                    autofocus: true,
                    minLines: 2,
                    maxLines: 6,
                    onChanged: (value) => update(() => text = value.trim()),
                    decoration: InputDecoration(
                      filled: true,
                      fillColor: ios.fill,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    [
                      if (hasImages) '仅发送文字，原图不会重发。',
                      if (inPlace)
                        '修改后将重新发送这条消息。'
                      else
                        temporary
                            ? '重新发送会替换这条消息及后续对话。'
                            : '将在新对话中继续，原对话保留在历史记录里。',
                    ].join(),
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.45,
                      color: ios.secondary,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 8,
                    children: [
                      TextButton(
                        onPressed: () => Navigator.pop(context),
                        style: TextButton.styleFrom(foregroundColor: ink),
                        child: const Text('取消'),
                      ),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          textStyle: Theme.of(context).textTheme.labelLarge,
                          backgroundColor: ink,
                          foregroundColor: ios.cell,
                          shape: const StadiumBorder(),
                        ),
                        onPressed: text.isEmpty || text == original
                            ? null
                            : () => Navigator.pop(context, text),
                        child: const Text('重新发送'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}
