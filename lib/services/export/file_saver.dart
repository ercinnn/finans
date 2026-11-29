import 'dart:typed_data';

import 'file_saver_io.dart' if (dart.library.js_interop) 'file_saver_web.dart' as impl;

/// Webde dosyayı indirir; Android'de paylaşım menüsünü açar
/// (Drive'a kaydet, e-postayla gönder, WhatsApp vb.).
Future<void> saveFile(Uint8List bytes, String filename, String mimeType) => impl.saveFile(bytes, filename, mimeType);
