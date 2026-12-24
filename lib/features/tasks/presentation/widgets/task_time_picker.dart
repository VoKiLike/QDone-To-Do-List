import 'dart:async';
import 'package:flutter/gestures.dart' show kLongPressTimeout, kTouchSlop;
import 'package:flutter/material.dart';

/// Retain the native dial, digits IME, validation and 12/24h accessibility.
Future<TimeOfDay?> showTaskTimePicker(
  BuildContext context,
  TimeOfDay initial, {
  bool useRootNavigator = false,
}) {
  final scope = GlobalKey<_TimeInputScopeState>();
  return showTimePicker(
    context: context,
    initialTime: initial,
    useRootNavigator: useRootNavigator,
    onEntryModeChanged: (mode) {
      if (mode == TimePickerEntryMode.input) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          scope.currentState?.enter();
        });
      }
    },
    builder: (_, child) => _TimeInputScope(key: scope, child: child!),
  );
}

class _TimeInputScope extends StatefulWidget {
  const _TimeInputScope({super.key, required this.child});
  final Widget child;
  @override
  State<_TimeInputScope> createState() => _TimeInputScopeState();
}

// Material's hour field submits a generic request to its nearest scope instead
// of advancing the Android IME action labeled Next. Resolve that request only
// when the actual hour field owns primary focus; never intercept another route.
class _TimeEntryFocus extends FocusScopeNode {
  _TimeEntryFocus(this.nextMinute);
  final FocusNode? Function() nextMinute;
  @override
  void requestFocus([FocusNode? node]) =>
      super.requestFocus(node ?? nextMinute());
}

class _TimeInputScopeState extends State<_TimeInputScope> {
  late final _TimeEntryFocus keyboardScope = _TimeEntryFocus(() {
    if (fields.length != 2 || !fields.keys.first.hasPrimaryFocus) return null;
    return fields.keys.last;
  });
  final fields = <FocusNode, VoidCallback>{};
  final initialTexts = <FocusNode, String>{};
  List<(Element, TextField)> list() {
    final all = <(Element, TextField)>[];
    void collect(Element e) {
      final w = e.widget;
      if (w is TextField && w.focusNode != null && w.controller != null) {
        all.add((e, w));
      } else {
        e.visitChildren(collect);
      }
    }

    context.visitChildElements(collect);
    return all;
  }

  void select(TextField w) {
    final c = w.controller!;
    if (!w.focusNode!.hasFocus ||
        c.text != initialTexts[w.focusNode] ||
        !c.value.composing.isCollapsed) {
      return;
    }
    c.selection = TextSelection(baseOffset: 0, extentOffset: c.text.length);
  }

  void detach() {
    for (final e in fields.entries) {
      e.key.removeListener(e.value);
    }
    fields.clear();
    initialTexts.clear();
  }

  void enter() {
    detach();
    final all = list();
    for (final (_, w) in all) {
      final f = w.focusNode!;
      void change() {
        if (!f.hasFocus) return;
        initialTexts[f] = w.controller!.text;
        scheduleMicrotask(() {
          if (mounted && fields.containsKey(f)) select(w);
        });
      }

      fields[f] = change;
      f.addListener(change);
      if (f.hasFocus) change();
    }
    if (all.isNotEmpty) {
      final w = all.first.$2;
      initialTexts[w.focusNode!] = w.controller!.text;
      w.focusNode!.requestFocus();
      select(w);
    }
  }

  @override
  void dispose() {
    detach();
    keyboardScope.dispose();
    super.dispose();
  }

  Offset? down;
  Duration? at;
  @override
  Widget build(BuildContext context) => FocusScope(
    node: keyboardScope,
    child: Listener(
      onPointerDown: (e) {
        down = e.position;
        at = e.timeStamp;
      },
      onPointerCancel: (_) {
        down = null;
      },
      onPointerUp: (e) {
        if (down == null ||
            at == null ||
            (e.position - down!).distance > kTouchSlop ||
            e.timeStamp - at! >= kLongPressTimeout) {
          return;
        }
        for (final (el, w) in list()) {
          final box = el.findRenderObject();
          if (box is! RenderBox ||
              !box.hasSize ||
              !(Offset.zero & box.size).contains(
                box.globalToLocal(e.position),
              )) {
            continue;
          }
          final was = w.controller!.text;
          scheduleMicrotask(() {
            if (mounted && el.mounted && w.controller!.text == was) select(w);
          });
          break;
        }
      },
      child: widget.child,
    ),
  );
}
