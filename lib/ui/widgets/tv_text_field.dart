import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/services/tv_input_bridge.dart';
import '../../core/theme/app_theme.dart';

/// Focus-safe text field for Android TV / Google TV and standard touch/keyboard.
///
/// Behavior:
/// - D-pad arrow traversal stops once on an outer wrapper (`tv_input_wrapper`)
///   instead of ambushing users with Gboard merely by scrolling past the field.
/// - Pressing OK/Select/Enter/Space/GameButtonA on the focused wrapper opens
///   the native Android TV `EditText` dialog (via [TvInputBridge]) when
///   available so Gboard TV receives hardware D-pad navigation cleanly; on
///   non-Android hosts or headless widget tests it falls back cleanly to
///   focusing the inline [TextField] and invoking `TextInput.show`.
/// - Exiting inline edit mode restores focus to the wrapper [FocusNode]
///   rather than stranding focus on `null`.
class TvTextField extends StatefulWidget {
  final TextEditingController controller;
  final FocusNode? focusNode;
  final String dialogLabel;
  final String hintText;
  final int maxLines;
  final TextInputAction textInputAction;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final ValueChanged<String>? onDialogConfirmed;
  final Widget? prefixIcon;
  final Widget? suffixIcon;
  final TextStyle? style;
  final TextStyle? hintStyle;
  final EdgeInsetsGeometry? contentPadding;
  final TextDirection textDirection;
  final bool showHintBadge;

  const TvTextField({
    super.key,
    required this.controller,
    required this.dialogLabel,
    required this.hintText,
    this.focusNode,
    this.maxLines = 1,
    this.textInputAction = TextInputAction.done,
    this.onChanged,
    this.onSubmitted,
    this.onDialogConfirmed,
    this.prefixIcon,
    this.suffixIcon,
    this.style,
    this.hintStyle,
    this.contentPadding,
    this.textDirection = TextDirection.rtl,
    this.showHintBadge = true,
  });

  @override
  State<TvTextField> createState() => _TvTextFieldState();
}

class _TvTextFieldState extends State<TvTextField> {
  static const String wrapperDebugLabel = 'tv_input_wrapper';

  late final FocusNode _wrapperFocusNode;
  late final FocusNode _textFocusNode;
  late final bool _ownsTextFocusNode;
  bool _wrapperFocused = false;
  bool _textFocused = false;
  bool _dialogOpening = false;

  @override
  void initState() {
    super.initState();
    _wrapperFocusNode = FocusNode(debugLabel: wrapperDebugLabel);
    _ownsTextFocusNode = widget.focusNode == null;
    _textFocusNode = widget.focusNode ?? FocusNode();
    _textFocusNode.skipTraversal = true;
    _textFocusNode.addListener(_onTextFocusChanged);

    final previousOnKey = _textFocusNode.onKeyEvent;
    _textFocusNode.onKeyEvent = (node, event) {
      if (event is KeyDownEvent) {
        if (widget.maxLines == 1) {
          if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
            if (_wrapperFocusNode.canRequestFocus) {
              _wrapperFocusNode.nextFocus();
            } else {
              node.nextFocus();
            }
            return KeyEventResult.handled;
          }
          if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
            _exitToWrapper();
            return KeyEventResult.handled;
          }
        }
        if (event.logicalKey == LogicalKeyboardKey.escape ||
            event.logicalKey == LogicalKeyboardKey.goBack ||
            event.logicalKey == LogicalKeyboardKey.browserBack) {
          _exitToWrapper();
          return KeyEventResult.handled;
        }
        // If inline software keyboard was dismissed via Back while TextField
        // retained focus, pressing Select/GameButtonA re-shows the keyboard.
        if (event.logicalKey == LogicalKeyboardKey.select ||
            event.logicalKey == LogicalKeyboardKey.gameButtonA) {
          _reopenInlineKeyboard();
          return KeyEventResult.handled;
        }
      }
      if (previousOnKey != null) {
        return previousOnKey(node, event);
      }
      return KeyEventResult.ignored;
    };
  }

  @override
  void dispose() {
    _textFocusNode.removeListener(_onTextFocusChanged);
    if (_ownsTextFocusNode) {
      _textFocusNode.dispose();
    }
    _wrapperFocusNode.dispose();
    super.dispose();
  }

  void _onTextFocusChanged() {
    if (!mounted) return;
    final focused = _textFocusNode.hasFocus;
    if (_textFocused != focused) {
      setState(() => _textFocused = focused);
    }
    if (focused) {
      _ensureVisible();
    }
  }

  void _ensureVisible() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_wrapperFocusNode.hasPrimaryFocus || _textFocusNode.hasFocus) {
        Scrollable.ensureVisible(
          context,
          alignment: 0.35,
          duration: const Duration(milliseconds: 150),
          curve: Curves.easeInOut,
        );
      }
    });
  }

  void _exitToWrapper() {
    if (!mounted) return;
    if (_wrapperFocusNode.canRequestFocus) {
      _wrapperFocusNode.requestFocus();
    } else {
      _textFocusNode.unfocus();
    }
  }

  void _reopenInlineKeyboard() {
    try {
      SystemChannels.textInput.invokeMethod<void>('TextInput.show');
    } catch (_) {
      // Safe no-op in tests or unsupported platforms.
    }
  }

  Future<void> _activateInput() async {
    if (_dialogOpening || !mounted) return;
    _dialogOpening = true;
    try {
      final result = await TvInputBridge.openTextInput(
        label: widget.dialogLabel,
        initialText: widget.controller.text,
        hint: widget.hintText,
        maxLines: widget.maxLines,
        actionType:
            widget.textInputAction == TextInputAction.search ? 'search' : 'done',
      );
      if (!mounted) return;
      if (result != null) {
        if (result.confirmed) {
          widget.controller.value = TextEditingValue(
            text: result.text,
            selection: TextSelection.collapsed(offset: result.text.length),
          );
          widget.onChanged?.call(result.text);
          if (widget.onDialogConfirmed != null) {
            widget.onDialogConfirmed!(result.text);
          } else {
            widget.onSubmitted?.call(result.text);
          }
        }
        _wrapperFocusNode.requestFocus();
        return;
      }
    } finally {
      _dialogOpening = false;
    }

    if (!mounted) return;
    _textFocusNode.requestFocus();
    _reopenInlineKeyboard();
  }

  Future<void> _handleTextFieldTap() async {
    final isTv = await TvInputBridge.isTvDevice();
    if (!mounted) return;
    if (isTv) {
      await _activateInput();
    }
  }

  @override
  Widget build(BuildContext context) {
    final showWrapperHighlight = _wrapperFocused && !_textFocused;

    return Focus(
      focusNode: _wrapperFocusNode,
      onFocusChange: (f) {
        if (mounted) {
          setState(() => _wrapperFocused = f);
        }
        if (f) _ensureVisible();
      },
      onKeyEvent: (node, event) {
        if (node.hasPrimaryFocus && event is KeyDownEvent) {
          if (event.logicalKey == LogicalKeyboardKey.select ||
              event.logicalKey == LogicalKeyboardKey.enter ||
              event.logicalKey == LogicalKeyboardKey.numpadEnter ||
              event.logicalKey == LogicalKeyboardKey.space ||
              event.logicalKey == LogicalKeyboardKey.gameButtonA) {
            _activateInput();
            return KeyEventResult.handled;
          }
        }
        return KeyEventResult.ignored;
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          border: showWrapperHighlight
              ? Border.all(color: AppTheme.focusBorder, width: 2.5)
              : Border.all(color: Colors.transparent, width: 2.5),
          boxShadow: showWrapperHighlight
              ? [
                  BoxShadow(
                    color: AppTheme.goldPrimary.withValues(alpha: 0.45),
                    blurRadius: 12,
                    spreadRadius: 1,
                  ),
                ]
              : null,
        ),
        child: Stack(
          alignment: Alignment.centerLeft,
          children: [
            TextField(
              controller: widget.controller,
              focusNode: _textFocusNode,
              maxLines: widget.maxLines,
              textInputAction: widget.textInputAction,
              enableInteractiveSelection: true,
              textDirection: widget.textDirection,
              onTap: _handleTextFieldTap,
              onChanged: widget.onChanged,
              onSubmitted: (text) {
                _exitToWrapper();
                widget.onSubmitted?.call(text);
              },
              onTapOutside: (_) => _textFocusNode.unfocus(),
              style: widget.style ??
                  const TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 20,
                    color: AppTheme.textPrimary,
                  ),
              decoration: InputDecoration(
                hintText: widget.hintText,
                hintStyle: widget.hintStyle ??
                    const TextStyle(
                      fontFamily: 'Cairo',
                      color: AppTheme.textSecondary,
                      fontSize: 18,
                    ),
                prefixIcon: widget.prefixIcon,
                suffixIcon: widget.suffixIcon,
                filled: true,
                fillColor: AppTheme.emeraldMid,
                enabledBorder: OutlineInputBorder(
                  borderSide:
                      const BorderSide(color: AppTheme.emeraldLight, width: 1),
                  borderRadius: BorderRadius.circular(12),
                ),
                focusedBorder: OutlineInputBorder(
                  borderSide:
                      const BorderSide(color: AppTheme.goldPrimary, width: 2),
                  borderRadius: BorderRadius.circular(12),
                ),
                contentPadding: widget.contentPadding ??
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              ),
            ),
            if (widget.showHintBadge && showWrapperHighlight && widget.suffixIcon == null)
              Positioned(
                left: 12,
                child: IgnorePointer(
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: AppTheme.goldPrimary.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: AppTheme.goldDim, width: 1),
                    ),
                    child: const Text(
                      'اضغط OK للكتابة ⌨',
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: AppTheme.goldPrimary,
                      ),
                      textDirection: TextDirection.rtl,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
