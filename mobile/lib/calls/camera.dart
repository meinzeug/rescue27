import 'package:flutter/services.dart';
import 'capture.dart';

/// Front camera only. Frames are upright, unmirrored, independent JPEG images.
final class CallCamera extends CallCapture {
  CallCamera() : super(const MethodChannel('org.rescue27.app/call_camera'));
  static const maxFrameBytes = 32 * 1024;

  @override
  Uint8List? packet(Uint8List bytes) =>
      bytes.length >= 4 &&
          bytes.length <= maxFrameBytes &&
          bytes[0] == 0xff &&
          bytes[1] == 0xd8 &&
          bytes[bytes.length - 2] == 0xff &&
          bytes.last == 0xd9
      ? bytes
      : null;
}
