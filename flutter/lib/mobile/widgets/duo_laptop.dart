import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../common.dart';
import '../../common/widgets/subnet_ui.dart';
import '../../consts.dart';
import '../../models/input_model.dart';
import '../../models/model.dart';
import '../../models/platform_model.dart';

/// Laptop posture of a foldable iPhone (iPhone Duo): half open, between about
/// 80 and 140 degrees, and turned so the fold runs across the window. The remote
/// screen then sits above the fold, with a keyboard deck and touchpad below it.
class DuoLaptopPosture {
  static const _channel = EventChannel('com.zibochen.subnetdesk/hinge');
  static const _minAngle = 80.0;
  static const _maxAngle = 140.0;
  // Once in laptop posture, widen the range so the layout does not flicker
  // while the hinge rests near either end.
  static const _hysteresis = 5.0;

  /// The fold line, in the window's logical coordinates, while the hinge is in
  /// the laptop range and the fold runs across the window; null otherwise.
  final fold = ValueNotifier<Rect?>(null);

  StreamSubscription<dynamic>? _subscription;

  void start() {
    if (!isIOS || _subscription != null) return;
    _subscription = _channel.receiveBroadcastStream().listen(
      onHinge,
      onError: (Object e) {
        debugPrint('Hinge stream: $e');
        fold.value = null;
      },
    );
  }

  void dispose() {
    _subscription?.cancel();
    _subscription = null;
    fold.dispose();
  }

  @visibleForTesting
  void onHinge(dynamic event) {
    fold.value = _laptopFold(event);
  }

  Rect? _laptopFold(dynamic event) {
    if (event is! Map || event['available'] != true) return null;
    double? read(String key) => (event[key] as num?)?.toDouble();
    final angle = read('angle');
    final x = read('foldX');
    final y = read('foldY');
    final w = read('foldWidth');
    final h = read('foldHeight');
    if (angle == null || x == null || y == null || w == null || h == null) {
      return null;
    }
    final margin = fold.value == null ? 0.0 : _hysteresis;
    if (angle < _minAngle - margin || angle > _maxAngle + margin) return null;
    // A fold running down the window is book posture, not laptop posture.
    if (w <= h) return null;
    return Rect.fromLTWH(x, y, w, h);
  }

  /// Where to split a window of [size]: the fold's distance from the top, or
  /// null when the fold does not cross the window near its middle.
  double? splitFor(Size size) {
    final f = fold.value;
    if (f == null || size.isEmpty) return null;
    if (f.left > 1 || f.right < size.width - 1) return null;
    if (f.top < size.height * 0.3 || f.top > size.height * 0.7) return null;
    return f.top;
  }
}

abstract final class _DeckColors {
  static const base = Color(0xFF2C2633);
  static const baseBottom = Color(0xFF211E27);
  static const key = Color(0xFF17141B);
  static const keyPressed = Color(0xFF2A2430);
  static const keyText = Color(0xFFF0EAF5);
  static const keyTextMuted = Color(0xFFB4AABB);
  static const lilac = Color(0xFFC7BAE8);
  static const pad = Color(0xFF39313F);
  static const padEdge = Color(0xFF574D5E);
}

/// The lower half in laptop posture: session controls, keys and a touchpad.
class DuoLaptopDeck extends StatefulWidget {
  final FFI ffi;
  final bool keyboardVisible;
  final VoidCallback onClose;
  final VoidCallback onDisplayOptions;
  final VoidCallback onToggleKeyboard;
  final VoidCallback onChat;
  final VoidCallback onMore;

  const DuoLaptopDeck({
    super.key,
    required this.ffi,
    required this.keyboardVisible,
    required this.onClose,
    required this.onDisplayOptions,
    required this.onToggleKeyboard,
    required this.onChat,
    required this.onMore,
  });

  @override
  State<DuoLaptopDeck> createState() => _DuoLaptopDeckState();
}

class _DuoLaptopDeckState extends State<DuoLaptopDeck> {
  static const _gap = 5.0;

  InputModel get _input => widget.ffi.inputModel;

  void _key(String name) => _input.inputKey(name);

  void _toggleModifier(void Function() toggle) => setState(toggle);

  void _shortcut(bool isMac, String key) {
    final old = isMac ? _input.command : _input.ctrl;
    if (isMac) {
      _input.command = true;
    } else {
      _input.ctrl = true;
    }
    _input.inputKey(key);
    if (isMac) {
      _input.command = old;
    } else {
      _input.ctrl = old;
    }
  }

  @override
  Widget build(BuildContext context) {
    final ffiModel = Provider.of<FfiModel>(context);
    final canControl = !ffiModel.viewOnly && ffiModel.keyboard;
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [_DeckColors.base, _DeckColors.baseBottom],
        ),
      ),
      child: Stack(
        children: [
          // The shadow the upper screen casts across the hinge.
          const Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: 10,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0x66000000), Color(0x00000000)],
                ),
              ),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              child: Column(
                children: [
                  _toolbar(ffiModel, canControl),
                  if (canControl) ...[
                    const SizedBox(height: 8),
                    _functionRow(),
                    const SizedBox(height: _gap),
                    _navigationRow(ffiModel),
                    const SizedBox(height: _gap),
                    _modifierRow(ffiModel),
                  ],
                  const SizedBox(height: 12),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        // Centered between palm rests, as on a MacBook.
                        final width = max(
                          constraints.maxWidth * 0.74,
                          min(constraints.maxWidth, 320.0),
                        );
                        return Center(
                          child: SizedBox(
                            width: width,
                            height: constraints.maxHeight,
                            child: DuoTouchpad(
                              ffi: widget.ffi,
                              enabled: canControl,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _toolbar(FfiModel ffiModel, bool canControl) {
    final isAndroidPeer = ffiModel.isPeerAndroid;
    return SizedBox(
      height: 38,
      child: Row(
        children: [
          _ToolbarButton(
            icon: Icons.close,
            tooltip: subnetText(context, '关闭', 'Close'),
            onPressed: widget.onClose,
          ),
          _ToolbarButton(
            icon: Icons.tv,
            tooltip: subnetText(context, '显示设置', 'Display settings'),
            onPressed: widget.onDisplayOptions,
          ),
          if (canControl)
            _ToolbarButton(
              icon: widget.keyboardVisible
                  ? Icons.keyboard_hide
                  : Icons.keyboard,
              tooltip: subnetText(context, '键盘', 'Keyboard'),
              active: widget.keyboardVisible,
              onPressed: widget.onToggleKeyboard,
            ),
          if (canControl && !isAndroidPeer)
            _ToolbarButton(
              icon: ffiModel.touchMode ? Icons.touch_app : Icons.mouse,
              tooltip: ffiModel.touchMode
                  ? subnetText(context, '触屏模式', 'Touch mode')
                  : subnetText(context, '鼠标模式', 'Mouse mode'),
              onPressed: () {
                ffiModel.toggleTouchMode();
                bind.mainSetLocalOption(
                  key: kOptionTouchMode,
                  value: ffiModel.touchMode ? 'Y' : 'N',
                );
              },
            ),
          if (canControl && isAndroidPeer)
            _ToolbarButton(
              icon: Icons.build,
              tooltip: subnetText(context, '移动端操作', 'Mobile actions'),
              onPressed: () => widget.ffi.dialogManager
                  .toggleMobileActionsOverlay(ffi: widget.ffi),
            ),
          _ToolbarButton(
            icon: Icons.message,
            tooltip: subnetText(context, '聊天', 'Chat'),
            onPressed: widget.onChat,
          ),
          _ToolbarButton(
            icon: Icons.more_horiz,
            tooltip: subnetText(context, '更多', 'More'),
            onPressed: widget.onMore,
          ),
          const Spacer(),
          const Icon(Icons.laptop_mac, size: 18, color: Color(0x66F0EAF5)),
        ],
      ),
    );
  }

  /// Keys laid out as one row, each taking [flex] tenths of a key's width.
  Widget _row(double height, List<(double, Widget)> keys) {
    final children = <Widget>[];
    for (final (flex, key) in keys) {
      if (children.isNotEmpty) children.add(const SizedBox(width: _gap));
      children.add(Expanded(flex: (flex * 10).round(), child: key));
    }
    return SizedBox(
      height: height,
      child: Row(children: children),
    );
  }

  Widget _functionRow() {
    return _row(28, [
      (1.3, _Keycap(label: 'esc', onPressed: () => _key('VK_ESCAPE'))),
      for (var i = 1; i <= 12; ++i)
        (
          1.0,
          _Keycap(
            label: 'F$i',
            fontSize: 10.5,
            onPressed: () => _key('VK_F$i'),
          ),
        ),
      (
        1.3,
        _Keycap(label: 'Del', repeat: true, onPressed: () => _key('VK_DELETE')),
      ),
    ]);
  }

  Widget _navigationRow(FfiModel ffiModel) {
    final platform = ffiModel.pi.platform;
    final pcKeys =
        platform == kPeerPlatformWindows || platform == kPeerPlatformLinux;
    return _row(34, [
      (1.4, _Keycap(label: 'Tab', onPressed: () => _key('VK_TAB'))),
      (1.0, _Keycap(label: 'Home', onPressed: () => _key('VK_HOME'))),
      (1.0, _Keycap(label: 'End', onPressed: () => _key('VK_END'))),
      (
        1.0,
        _Keycap(label: 'PgUp', repeat: true, onPressed: () => _key('VK_PRIOR')),
      ),
      (
        1.0,
        _Keycap(label: 'PgDn', repeat: true, onPressed: () => _key('VK_NEXT')),
      ),
      (1.0, _Keycap(label: 'Ins', onPressed: () => _key('VK_INSERT'))),
      if (pcKeys) ...[
        (1.0, _Keycap(label: 'PrtSc', onPressed: () => _key('VK_SNAPSHOT'))),
        (1.0, _Keycap(label: 'ScrLk', onPressed: () => _key('VK_SCROLL'))),
        (1.0, _Keycap(label: 'Pause', onPressed: () => _key('VK_PAUSE'))),
        (1.0, _Keycap(label: 'Menu', onPressed: () => _key('Apps'))),
      ],
      (
        1.6,
        _Keycap(
          icon: Icons.backspace_outlined,
          repeat: true,
          onPressed: () => _key('VK_BACK'),
        ),
      ),
    ]);
  }

  Widget _modifierRow(FfiModel ffiModel) {
    final isMac = ffiModel.pi.platform == kPeerPlatformMacOS;
    return _row(34, [
      (
        1.4,
        _Keycap(
          label: isMac ? '⇧ shift' : 'Shift',
          active: _input.shift,
          onPressed: () => _toggleModifier(() => _input.shift = !_input.shift),
        ),
      ),
      (
        1.1,
        _Keycap(
          label: isMac ? '⌃ control' : 'Ctrl',
          active: _input.ctrl,
          onPressed: () => _toggleModifier(() => _input.ctrl = !_input.ctrl),
        ),
      ),
      (
        1.1,
        _Keycap(
          label: isMac ? '⌥ option' : 'Alt',
          active: _input.alt,
          onPressed: () => _toggleModifier(() => _input.alt = !_input.alt),
        ),
      ),
      (
        1.2,
        _Keycap(
          label: isMac ? '⌘ command' : 'Win',
          active: _input.command,
          onPressed: () =>
              _toggleModifier(() => _input.command = !_input.command),
        ),
      ),
      (3.0, _Keycap(label: '', onPressed: () => _key('VK_SPACE'))),
      (
        1.1,
        _Keycap(
          label: isMac ? '⌘C' : 'Ctrl+C',
          fontSize: 10.5,
          onPressed: () => _shortcut(isMac, 'VK_C'),
        ),
      ),
      (
        1.1,
        _Keycap(
          label: isMac ? '⌘V' : 'Ctrl+V',
          fontSize: 10.5,
          onPressed: () => _shortcut(isMac, 'VK_V'),
        ),
      ),
      (
        1.1,
        _Keycap(
          label: isMac ? '⌘S' : 'Ctrl+S',
          fontSize: 10.5,
          onPressed: () => _shortcut(isMac, 'VK_S'),
        ),
      ),
      (
        1.5,
        _Keycap(icon: Icons.keyboard_return, onPressed: () => _key('VK_ENTER')),
      ),
      (3.2, _arrowCluster()),
    ]);
  }

  /// The inverted-T arrows, with half-height up and down keys.
  Widget _arrowCluster() {
    const half = 2.0;
    return Row(
      children: [
        Expanded(
          child: _Keycap(
            icon: Icons.arrow_left,
            iconSize: 24,
            repeat: true,
            onPressed: () => _key('VK_LEFT'),
          ),
        ),
        const SizedBox(width: half),
        Expanded(
          child: Column(
            children: [
              Expanded(
                child: _Keycap(
                  icon: Icons.arrow_drop_up,
                  iconSize: 24,
                  repeat: true,
                  onPressed: () => _key('VK_UP'),
                ),
              ),
              const SizedBox(height: half),
              Expanded(
                child: _Keycap(
                  icon: Icons.arrow_drop_down,
                  iconSize: 24,
                  repeat: true,
                  onPressed: () => _key('VK_DOWN'),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: half),
        Expanded(
          child: _Keycap(
            icon: Icons.arrow_right,
            iconSize: 24,
            repeat: true,
            onPressed: () => _key('VK_RIGHT'),
          ),
        ),
      ],
    );
  }
}

class _ToolbarButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  final bool active;

  const _ToolbarButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.active = false,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: Tooltip(
        message: tooltip,
        child: Material(
          color: active ? _DeckColors.lilac : const Color(0x14FFFFFF),
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: onPressed,
            child: SizedBox(
              width: 40,
              height: 38,
              child: Icon(
                icon,
                size: 20,
                color: active ? _DeckColors.baseBottom : _DeckColors.keyText,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A key that acts as it goes down, like a hardware key. With [repeat], holding
/// it repeats the key.
class _Keycap extends StatefulWidget {
  final String? label;
  final IconData? icon;
  final bool active;
  final bool repeat;
  final double fontSize;
  final double iconSize;
  final VoidCallback onPressed;

  const _Keycap({
    this.label,
    this.icon,
    this.active = false,
    this.repeat = false,
    this.fontSize = 11.5,
    this.iconSize = 16,
    required this.onPressed,
  });

  @override
  State<_Keycap> createState() => _KeycapState();
}

class _KeycapState extends State<_Keycap> {
  static const _repeatDelay = Duration(milliseconds: 420);
  static const _repeatInterval = Duration(milliseconds: 70);

  bool _down = false;
  Timer? _repeatTimer;

  void _press() {
    setState(() => _down = true);
    HapticFeedback.selectionClick();
    widget.onPressed();
    if (widget.repeat) {
      _repeatTimer?.cancel();
      _repeatTimer = Timer(_repeatDelay, () {
        _repeatTimer = Timer.periodic(
          _repeatInterval,
          (_) => widget.onPressed(),
        );
      });
    }
  }

  void _release() {
    _repeatTimer?.cancel();
    _repeatTimer = null;
    if (mounted) setState(() => _down = false);
  }

  @override
  void dispose() {
    _repeatTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final active = widget.active;
    final color = active
        ? _DeckColors.lilac
        : (_down ? _DeckColors.keyPressed : _DeckColors.key);
    final fg = active ? _DeckColors.baseBottom : _DeckColors.keyText;
    return Semantics(
      button: true,
      toggled: active ? true : null,
      label: widget.label,
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (_) => _press(),
        onPointerUp: (_) => _release(),
        onPointerCancel: (_) => _release(),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 60),
          transform: Matrix4.translationValues(0, _down ? 1 : 0, 0),
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(6),
            border: const Border(
              top: BorderSide(color: Color(0x1AFFFFFF), width: 0.8),
            ),
            boxShadow: _down
                ? null
                : const [
                    BoxShadow(
                      color: Color(0x66000000),
                      offset: Offset(0, 1),
                      blurRadius: 1.5,
                    ),
                  ],
          ),
          alignment: Alignment.center,
          child: widget.icon != null
              ? Icon(widget.icon, size: widget.iconSize, color: fg)
              : FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: Text(
                      widget.label ?? '',
                      maxLines: 1,
                      style: TextStyle(
                        color: fg,
                        fontSize: widget.fontSize,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}

enum _PadMode { idle, pointing, scrolling, dragging }

/// A trackpad that drives the remote cursor the way a MacBook trackpad does:
/// - one finger moves the cursor, tap to click;
/// - two fingers scroll, tap with two fingers to right-click;
/// - double-tap and drag, or drag with three fingers, to hold the left button;
/// - tap with three fingers for a middle click.
class DuoTouchpad extends StatefulWidget {
  final FFI ffi;
  final bool enabled;

  const DuoTouchpad({super.key, required this.ffi, required this.enabled});

  @override
  State<DuoTouchpad> createState() => _DuoTouchpadState();
}

class _DuoTouchpadState extends State<DuoTouchpad> {
  static const _tapSlop = 9.0;
  static const _tapMaxDuration = Duration(milliseconds: 300);
  static const _multiTapMaxDuration = Duration(milliseconds: 380);
  // How long a single click waits to see whether the tap starts a double-tap
  // or a tap-and-drag.
  static const _doubleTapWindow = Duration(milliseconds: 250);
  static const _baseGain = 1.15;

  final Map<int, Offset> _touches = {};
  int _maxTouches = 0;
  Duration _gestureStart = Duration.zero;
  double _travel = 0;
  // Finger speed for pointer acceleration, in logical pixels per millisecond,
  // measured over short windows since the fingers' events interleave.
  double _speed = 0;
  Duration? _speedWindowStart;
  double _speedWindowDistance = 0;
  // Scroll is sent about once a frame, not once per finger's event.
  Offset _pendingScroll = Offset.zero;
  int _pendingScrollEvents = 0;
  _PadMode _mode = _PadMode.idle;
  bool _leftHeld = false;
  Timer? _pendingClick;
  // This gesture began while a click was pending: a second tap makes a double
  // click, and a drag holds the button instead.
  bool _afterTap = false;
  bool _usedOnce = false;

  FFI get _ffi => widget.ffi;
  InputModel get _input => _ffi.inputModel;

  @override
  void didUpdateWidget(covariant DuoTouchpad oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled) _reset();
  }

  @override
  void dispose() {
    _pendingClick?.cancel();
    if (_leftHeld) _input.sendMouse('up', MouseButtons.left);
    super.dispose();
  }

  void _click(MouseButtons button) {
    HapticFeedback.lightImpact();
    _input.tap(button);
  }

  Future<void> _doubleClick() async {
    HapticFeedback.lightImpact();
    // In order, so the peer sees down, up, down, up.
    await _input.tap(MouseButtons.left);
    await _input.tap(MouseButtons.left);
  }

  void _reset() {
    _pendingClick?.cancel();
    _pendingClick = null;
    if (_leftHeld) {
      _leftHeld = false;
      _input.sendMouse('up', MouseButtons.left);
    }
    _touches.clear();
    _mode = _PadMode.idle;
    _afterTap = false;
  }

  void _onDown(PointerDownEvent e) {
    if (!widget.enabled) return;
    if (_touches.isEmpty) {
      _gestureStart = e.timeStamp;
      _speed = 0;
      _speedWindowStart = null;
      _speedWindowDistance = 0;
      _pendingScroll = Offset.zero;
      _pendingScrollEvents = 0;
      _maxTouches = 0;
      _travel = 0;
      _mode = _PadMode.idle;
      _afterTap = _pendingClick?.isActive ?? false;
      _pendingClick?.cancel();
      _pendingClick = null;
    }
    _touches[e.pointer] = e.localPosition;
    _maxTouches = max(_maxTouches, _touches.length);
    if (_touches.length > 1 && _afterTap) {
      // More fingers came down: the earlier tap was just a click.
      _afterTap = false;
      _click(MouseButtons.left);
    }
    setState(() => _usedOnce = true);
  }

  void _onMove(PointerMoveEvent e) {
    if (!_touches.containsKey(e.pointer)) return;
    _touches[e.pointer] = e.localPosition;
    final count = _touches.length;
    // Each finger's move shifts the centroid by its share.
    final delta = e.delta / count.toDouble();
    _travel += delta.distance;
    if (_mode == _PadMode.idle && _travel < _tapSlop) {
      setState(() {});
      return;
    }
    if (count >= 3) {
      _beginDrag();
    } else if (count == 2) {
      if (_mode == _PadMode.idle || _mode == _PadMode.pointing) {
        _mode = _PadMode.scrolling;
      }
    } else if (_mode == _PadMode.idle) {
      if (_afterTap) {
        _afterTap = false;
        _beginDrag();
      } else {
        _beginPointing();
      }
    }
    switch (_mode) {
      case _PadMode.pointing:
      case _PadMode.dragging:
        _moveCursor(delta, e.timeStamp);
        break;
      case _PadMode.scrolling:
        // Lifting one finger ends the scroll; the other does not point.
        if (count >= 2) {
          _pendingScroll += delta;
          if (++_pendingScrollEvents >= count) {
            _input.sendTouchpadScroll(_pendingScroll);
            _pendingScroll = Offset.zero;
            _pendingScrollEvents = 0;
          }
        }
        break;
      case _PadMode.idle:
        break;
    }
    setState(() {});
  }

  void _onUp(PointerUpEvent e) {
    if (_touches.remove(e.pointer) == null) return;
    if (_touches.isNotEmpty) {
      setState(() {});
      return;
    }
    final duration = e.timeStamp - _gestureStart;
    final maxDuration = _maxTouches > 1
        ? _multiTapMaxDuration
        : _tapMaxDuration;
    final isTap =
        _mode == _PadMode.idle && _travel < _tapSlop && duration <= maxDuration;
    if (_leftHeld) {
      _leftHeld = false;
      _input.sendMouse('up', MouseButtons.left);
    } else if (isTap) {
      switch (_maxTouches) {
        case 1:
          if (_afterTap) {
            _doubleClick();
          } else {
            _pendingClick = Timer(_doubleTapWindow, () {
              _pendingClick = null;
              if (mounted && widget.enabled) _click(MouseButtons.left);
            });
          }
          break;
        case 2:
          _click(MouseButtons.right);
          break;
        default:
          _click(MouseButtons.wheel);
      }
    } else if (_afterTap) {
      // A long, still second touch: the first tap still counts as a click.
      _click(MouseButtons.left);
    }
    _afterTap = false;
    _mode = _PadMode.idle;
    setState(() {});
  }

  void _onCancel(PointerCancelEvent e) {
    if (_touches.remove(e.pointer) == null) return;
    if (_touches.isEmpty) {
      if (_leftHeld) {
        _leftHeld = false;
        _input.sendMouse('up', MouseButtons.left);
      }
      _afterTap = false;
      _mode = _PadMode.idle;
    }
    setState(() {});
  }

  void _beginPointing() {
    _mode = _PadMode.pointing;
    _bringCursorIntoView();
  }

  void _beginDrag() {
    if (_mode == _PadMode.dragging) return;
    if (_mode == _PadMode.idle) _bringCursorIntoView();
    _mode = _PadMode.dragging;
    if (!_leftHeld) {
      _leftHeld = true;
      HapticFeedback.mediumImpact();
      _input.sendMouse('down', MouseButtons.left);
    }
  }

  /// If the cursor is off the visible canvas, put it in the middle first, so
  /// the user can see what they move.
  void _bringCursorIntoView() {
    if (_input.relativeMouseMode.value) return;
    final cursor = _ffi.cursorModel;
    if (cursor.getVisibleRect().inflate(1).contains(cursor.offset)) return;
    final size = _ffi.canvasModel.getSize();
    cursor.move(size.width / 2, size.height / 2);
  }

  void _moveCursor(Offset delta, Duration time) {
    final windowStart = _speedWindowStart ??= time;
    _speedWindowDistance += delta.distance;
    final windowMs = (time - windowStart).inMicroseconds / 1000.0;
    if (windowMs >= 12) {
      final speed = _speedWindowDistance / windowMs;
      _speed = _speed == 0 ? speed : (_speed + speed) / 2;
      _speedWindowStart = time;
      _speedWindowDistance = 0;
    }
    // Pointer acceleration: slow moves stay precise, fast flicks travel far.
    final gain = _baseGain * (1 + ((_speed - 0.25) * 1.3).clamp(0.0, 1.6));
    final move = delta * gain;
    if (_input.relativeMouseMode.value) {
      _input.sendMobileRelativeMouseMove(move.dx, move.dy);
    } else {
      _ffi.cursorModel.updatePan(move, Offset.zero, false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.enabled;
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: _onDown,
      onPointerMove: _onMove,
      onPointerUp: _onUp,
      onPointerCancel: _onCancel,
      child: Semantics(
        label: subnetText(context, '触控板', 'Touchpad'),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            gradient: const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFF3E3645), _DeckColors.pad],
            ),
            border: Border.all(color: _DeckColors.padEdge, width: 1),
            boxShadow: const [
              BoxShadow(
                color: Color(0x40000000),
                offset: Offset(0, 1),
                blurRadius: 2,
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(15),
            child: Stack(
              children: [
                for (final point in _touches.values)
                  Positioned(
                    left: point.dx - 22,
                    top: point.dy - 22,
                    child: IgnorePointer(
                      child: Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: _DeckColors.lilac.withValues(
                            alpha: _mode == _PadMode.dragging ? 0.32 : 0.18,
                          ),
                        ),
                      ),
                    ),
                  ),
                if (!enabled)
                  Center(
                    child: Text(
                      subnetText(
                        context,
                        '键盘和鼠标控制已关闭',
                        'Mouse and keyboard control is off',
                      ),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: _DeckColors.keyTextMuted,
                        fontSize: 13,
                      ),
                    ),
                  )
                else
                  Positioned(
                    left: 16,
                    right: 16,
                    bottom: 14,
                    child: IgnorePointer(
                      child: AnimatedOpacity(
                        opacity: _usedOnce ? 0 : 1,
                        duration: const Duration(milliseconds: 400),
                        child: Text(
                          '${subnetText(context, '轻点以点按 · 双指轻点以右键点按', 'Tap to click · Two-finger tap to right-click')}\n'
                          '${subnetText(context, '双指滚动 · 轻点两下并拖移以选择', 'Two fingers to scroll · Double-tap and drag to select')}',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: _DeckColors.keyTextMuted,
                            fontSize: 11.5,
                            height: 1.5,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
