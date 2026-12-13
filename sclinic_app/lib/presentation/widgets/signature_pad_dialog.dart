import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// Captures a patient/guardian handwritten signature on a canvas and exports PNG bytes.
class SignaturePadDialog extends StatefulWidget {
  const SignaturePadDialog({super.key, required this.title});

  final String title;

  @override
  State<SignaturePadDialog> createState() => _SignaturePadDialogState();
}

class _SignaturePadDialogState extends State<SignaturePadDialog> {
  final List<List<Offset>> _strokes = [];
  List<Offset> _current = [];

  Future<Uint8List> _exportPng() async {
    const size = Size(440, 180);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, Offset.zero & size);
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = Colors.white,
    );
    final paint = Paint()
      ..color = Colors.black
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round;
    for (final stroke in _strokes) {
      for (var i = 0; i + 1 < stroke.length; i++) {
        canvas.drawLine(stroke[i], stroke[i + 1], paint);
      }
    }
    final picture = recorder.endRecording();
    final image = await picture.toImage(size.width.toInt(), size.height.toInt());
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    return byteData!.buffer.asUint8List();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('يرجى التوقيع داخل الإطار أدناه:'),
            const SizedBox(height: 8),
            Container(
              width: 440,
              height: 180,
              decoration: BoxDecoration(
                color: Colors.white,
                border: Border.all(color: Color(0xFF4338CA)),
                borderRadius: BorderRadius.circular(8),
              ),
              child: GestureDetector(
                onPanStart: (d) {
                  setState(() {
                    _current = [d.localPosition];
                    _strokes.add(_current);
                  });
                },
                onPanUpdate: (d) {
                  setState(() {
                    _current.add(d.localPosition);
                  });
                },
                child: CustomPaint(
                  painter: _SignaturePainter(_strokes),
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => setState(() => _strokes.clear()),
          child: const Text('مسح'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('إلغاء'),
        ),
        FilledButton(
          onPressed: _strokes.isEmpty
              ? null
              : () async {
                  final bytes = await _exportPng();
                  if (!context.mounted) return;
                  Navigator.pop(context, bytes);
                },
          child: const Text('اعتماد التوقيع'),
        ),
      ],
    );
  }
}

class _SignaturePainter extends CustomPainter {
  const _SignaturePainter(this.strokes);

  final List<List<Offset>> strokes;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.black
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round;
    for (final stroke in strokes) {
      for (var i = 0; i + 1 < stroke.length; i++) {
        canvas.drawLine(stroke[i], stroke[i + 1], paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _SignaturePainter oldDelegate) => true;
}
