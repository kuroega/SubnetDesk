import 'package:flutter/material.dart';
import 'package:flutter_hbb/mobile/widgets/duo_laptop.dart';
import 'package:flutter_hbb/models/input_model.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

class _Session extends Fake implements FFI {
  @override
  final sessionId = const Uuid().v4obj();

  @override
  late final ffiModel = FfiModel(WeakReference(this));

  @override
  late final inputModel = InputModel(WeakReference(this));
}

Widget deck(FFI ffi, Size size) => MaterialApp(
  home: ChangeNotifierProvider<FfiModel>.value(
    value: ffi.ffiModel,
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox.fromSize(
        size: size,
        child: DuoLaptopDeck(
          ffi: ffi,
          keyboardVisible: false,
          onClose: () {},
          onDisplayOptions: () {},
          onToggleKeyboard: () {},
          onChat: () {},
          onMore: () {},
        ),
      ),
    ),
  ),
);

void main() {
  // The lower half of an iPhone Duo's inner screen in laptop posture, and a
  // narrower window.
  for (final size in const [Size(924, 657), Size(620, 440)]) {
    testWidgets('the deck lays out without overflow at $size', (tester) async {
      tester.view.physicalSize = size * 3;
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final ffi = _Session();
      await tester.pumpWidget(deck(ffi, size));
      expect(tester.takeException(), isNull);
      expect(find.text('esc'), findsOneWidget);
      expect(find.text('F12'), findsOneWidget);
      expect(find.byType(DuoTouchpad), findsOneWidget);
      final pad = tester.getSize(find.byType(DuoTouchpad));
      expect(pad.height, greaterThan(size.height * 0.35));
    });
  }

  testWidgets('modifier keys latch until pressed again', (tester) async {
    tester.view.physicalSize = const Size(924, 657) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final ffi = _Session();
    await tester.pumpWidget(deck(ffi, const Size(924, 657)));
    await tester.tap(find.text('Ctrl'));
    await tester.pump();
    expect(ffi.inputModel.ctrl, isTrue);
    await tester.tap(find.text('Ctrl'));
    await tester.pump();
    expect(ffi.inputModel.ctrl, isFalse);
  });
}
