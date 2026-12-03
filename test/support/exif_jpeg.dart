import 'dart:convert';
import 'dart:typed_data';

/// The JPEG fixture: an asymmetric 4x2 grayscale picture with a real EXIF block.
/// The orientation byte lives at offset 0x1E (low byte, little endian).
final Uint8List _jpegFixture = base64Decode(
  '/9j/4QAiRXhpZgAASUkqAAgAAAABABIBAwABAAAAAQAAAAAAAAD/4AAQSkZJRgABAQAAAQABAAD/'
  '2wBDAAEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEB'
  'AQEBAQEBAQEBAQH/wAALCAACAAQBAREA/8QAHwAAAQUBAQEBAQEAAAAAAAAAAAECAwQFBgcICQoL'
  '/8QAtRAAAgEDAwIEAwUFBAQAAAF9AQIDAAQRBRIhMUEGE1FhByJxFDKBkaEII0KxwRVS0fAkM2Jy'
  'ggkKFhcYGRolJicoKSo0NTY3ODk6Q0RFRkdISUpTVFVWV1hZWmNkZWZnaGlqc3R1dnd4eXqDhIWG'
  'h4iJipKTlJWWl5iZmqKjpKWmp6ipqrKztLW2t7i5usLDxMXGx8jJytLT1NXW19jZ2uHi4+Tl5ufo'
  '6erx8vP09fb3+Pn6/9oACAEBAAA/AP3m/wCCbfwC+BP/AAyZ8P8A/iyvwl/5bf8ANOPB3/Plp3/U'
  'Gr//2Q==',
);

/// Copies the fixture and writes [orientation] into its EXIF tag.
Uint8List jpegWithOrientation(int orientation) {
  final bytes = Uint8List.fromList(_jpegFixture);
  // The orientation SHORT is at offset 0x1E in little endian (low byte first).
  bytes[0x1E] = orientation & 0xFF;
  bytes[0x1F] = (orientation >> 8) & 0xFF;
  return bytes;
}

/// Changes only the dimensions in the JPEG header for descriptor tests.
Uint8List jpegWithDimensions(int width, int height) {
  final bytes = jpegWithOrientation(1);
  final marker = bytes.indexOf(0xC0);
  assert(bytes[marker - 1] == 0xFF);
  ByteData.sublistView(bytes)
    ..setUint16(marker + 4, height)
    ..setUint16(marker + 6, width);
  return bytes;
}
