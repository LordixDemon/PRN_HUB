import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../core/app_theme.dart';
import '../../core/tv_mode.dart';

/// Decorates the existing control, without introducing a second focus stop.
/// Keeping a focused tile alive also preserves its place when a route is popped.
class TvFocusFrame extends StatefulWidget {
  const TvFocusFrame({required this.child, this.radius = 14, super.key});

  final Widget child;
  final double radius;

  @override
  State<TvFocusFrame> createState() => _TvFocusFrameState();
}

class _TvFocusFrameState extends State<TvFocusFrame>
    with AutomaticKeepAliveClientMixin {
  bool _focused = false;

  @override
  bool get wantKeepAlive => _focused;

  /// Directional traversal reveals a control flush with the viewport's end,
  /// which cuts the focus border and the last text line on the bottom row.
  /// Leave a margin, with a single jump and only when the control is that
  /// close to the edge, so fully visible cards never move.
  void _keepClearOfTrailingEdge() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_focused) return;
      final object = context.findRenderObject();
      // The page's vertical scroll, not a horizontal row of chips or tabs
      // the control may sit in.
      final scrollable = Scrollable.maybeOf(context, axis: Axis.vertical);
      final viewport = scrollable?.context.findRenderObject();
      if (object is! RenderBox ||
          !object.attached ||
          viewport is! RenderBox ||
          !viewport.attached) {
        return;
      }
      final position = scrollable!.position;
      const margin = 24.0;
      final bottom = object.localToGlobal(Offset(0, object.size.height)).dy;
      final viewportBottom = viewport
          .localToGlobal(Offset(0, viewport.size.height))
          .dy;
      final overshoot = bottom + margin - viewportBottom;
      if (overshoot <= 0.5) return;
      final target = (position.pixels + overshoot).clamp(
        position.minScrollExtent,
        position.maxScrollExtent,
      );
      if (target - position.pixels > 0.5) position.jumpTo(target);
    });
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (!TvMode.of(context)) return widget.child;
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (focused) {
        if (_focused == focused) return;
        setState(() => _focused = focused);
        updateKeepAlive();
        if (focused) _keepClearOfTrailingEdge();
      },
      // Directional traversal already reveals offscreen controls. A second
      // animated scroll here moved even fully visible cards on every key press.
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(widget.radius),
          border: Border.all(
            color: _focused ? AppColors.orange : Colors.transparent,
            width: 2,
          ),
        ),
        // Reserve space in both states: the foreground border must never paint
        // over a label or move the content when remote focus changes.
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: RepaintBoundary(child: widget.child),
        ),
      ),
    );
  }
}

/// TV text entry is an explicit OK action, so arrows can leave the search bar.
class TvTextEntry extends StatelessWidget {
  const TvTextEntry({
    required this.controller,
    required this.hint,
    required this.onSubmitted,
    this.focusNode,
    this.autofocus = false,
    this.onDraftChanged,
    this.suggestions,
    this.applySuggestion,
    super.key,
  });

  final TextEditingController controller;
  final String hint;
  final ValueChanged<String> onSubmitted;
  final FocusNode? focusNode;
  final bool autofocus;

  /// Called as the draft is typed in the dialog, e.g. to look up suggestions.
  final ValueChanged<String>? onDraftChanged;

  /// Shown under the field while typing; choosing one submits
  /// `applySuggestion(draft, suggestion)`.
  final ValueListenable<List<String>>? suggestions;
  final String Function(String draft, String suggestion)? applySuggestion;

  Future<void> _edit(BuildContext context) async {
    final value = await showDialog<String>(
      context: context,
      builder: (_) => _TvTextEntryDialog(
        hint: hint,
        initialValue: controller.text,
        onDraftChanged: onDraftChanged,
        suggestions: suggestions,
        applySuggestion: applySuggestion,
      ),
    );
    if (!context.mounted) return;
    if (value == null) {
      // Cancelled: the draft typed in the dialog no longer applies.
      onDraftChanged?.call(controller.text);
      return;
    }
    controller.text = value;
    focusNode?.requestFocus();
    onSubmitted(value);
  }

  @override
  Widget build(BuildContext context) => TvFocusFrame(
    child: InkWell(
      focusNode: focusNode,
      autofocus: autofocus,
      onTap: () => _edit(context),
      borderRadius: BorderRadius.circular(14),
      child: InputDecorator(
        decoration: InputDecoration(
          prefixIcon: const Icon(Icons.search_rounded),
          suffixIcon: const Icon(Icons.keyboard_rounded),
        ),
        child: Text(
          controller.text.isEmpty ? hint : controller.text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    ),
  );
}

class _TvTextEntryDialog extends StatefulWidget {
  const _TvTextEntryDialog({
    required this.hint,
    required this.initialValue,
    this.onDraftChanged,
    this.suggestions,
    this.applySuggestion,
  });
  final String hint;
  final String initialValue;
  final ValueChanged<String>? onDraftChanged;
  final ValueListenable<List<String>>? suggestions;
  final String Function(String draft, String suggestion)? applySuggestion;

  @override
  State<_TvTextEntryDialog> createState() => _TvTextEntryDialogState();
}

class _TvTextEntryDialogState extends State<_TvTextEntryDialog> {
  late final _draft = TextEditingController(text: widget.initialValue);

  @override
  void dispose() {
    _draft.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text(widget.hint),
    content: SizedBox(
      width: 560,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _draft,
            autofocus: true,
            autocorrect: false,
            textInputAction: TextInputAction.search,
            onChanged: widget.onDraftChanged,
            onSubmitted: (value) => Navigator.pop(context, value),
          ),
          if (widget.suggestions case final suggestions?)
            ValueListenableBuilder<List<String>>(
              valueListenable: suggestions,
              builder: (context, items, _) => items.isEmpty
                  ? const SizedBox.shrink()
                  : Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Wrap(
                        spacing: 7,
                        runSpacing: 7,
                        children: [
                          for (final item in items)
                            TvFocusFrame(
                              child: ActionChip(
                                avatar: const Icon(Icons.add_rounded, size: 17),
                                label: Text(item),
                                onPressed: () => Navigator.pop(
                                  context,
                                  widget.applySuggestion?.call(
                                        _draft.text,
                                        item,
                                      ) ??
                                      item,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Отмена'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, _draft.text),
        child: const Text('Готово'),
      ),
    ],
  );
}

class TvBackIntent extends Intent {
  const TvBackIntent();
}

final tvShortcuts = <ShortcutActivator, Intent>{
  ...WidgetsApp.defaultShortcuts,
  const SingleActivator(LogicalKeyboardKey.select): const ActivateIntent(),
  const SingleActivator(LogicalKeyboardKey.gameButtonA): const ActivateIntent(),
  const SingleActivator(LogicalKeyboardKey.enter): const ActivateIntent(),
  const SingleActivator(LogicalKeyboardKey.numpadEnter): const ActivateIntent(),
  // The remote's Back key is deliberately not mapped: Android also delivers
  // it as a system back (popRoute) after the unhandled key-up, so handling
  // the key event too would pop twice per press. Escape keeps desktop
  // keyboards working as a remote.
  const SingleActivator(LogicalKeyboardKey.escape): const TvBackIntent(),
  const SingleActivator(LogicalKeyboardKey.gameButtonB): const TvBackIntent(),
};
