import 'package:material_ui/material_ui.dart';

void main() => runApp(const KioskApp());

/// Demo application. Replace it with your own application.
class KioskApp extends StatelessWidget {
  const KioskApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData.dark().copyWith(scaffoldBackgroundColor: Colors.black),
        home: const TouchTest(),
      );
}

/// Shows the display size and draws a circle under each finger.
class TouchTest extends StatefulWidget {
  const TouchTest({super.key});

  @override
  State<TouchTest> createState() => _TouchTestState();
}

class _TouchTestState extends State<TouchTest> {
  final Map<int, Offset> _touches = {};
  int _count = 0;

  void _down(PointerDownEvent event) {
    final at = event.localPosition;
    debugPrint('touch ${event.kind.name} ${at.dx.round()} ${at.dy.round()}');
    setState(() {
      _count++;
      _touches[event.pointer] = event.localPosition;
    });
  }

  void _move(PointerMoveEvent event) =>
      setState(() => _touches[event.pointer] = event.localPosition);

  void _up(PointerEvent event) =>
      setState(() => _touches.remove(event.pointer));

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final text = Theme.of(context).textTheme;
    return Scaffold(
      body: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: _down,
        onPointerMove: _move,
        onPointerUp: _up,
        onPointerCancel: _up,
        child: Stack(
          children: [
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Flutter kiosk', style: text.displayMedium),
                  Text('${size.width.toInt()} x ${size.height.toInt()}',
                      style: text.headlineSmall),
                  Text('Touches: $_count', style: text.headlineSmall),
                ],
              ),
            ),
            for (final point in _touches.values)
              Positioned(
                left: point.dx - 40,
                top: point.dy - 40,
                child: const CircleAvatar(
                    radius: 40, backgroundColor: Colors.tealAccent),
              ),
          ],
        ),
      ),
    );
  }
}
