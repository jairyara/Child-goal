/// Captura de evidencia (foto) in-app y subida al Worker.
///
/// La foto se toma SOLO con la cámara (no galería) → no se reusan imágenes
/// viejas o descargadas. El Worker calcula el hash y deduplica; aquí también lo
/// calculamos para enviarlo en la tarea.
library;

import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';

import '../api/api.dart';
import '../economy/models.dart';
import '../ui/ui_util.dart';

class CapturedEvidence {
  CapturedEvidence({
    required this.type,
    required this.hash,
    required this.capturedAt,
  });

  final EvidenceType type;
  final String hash;
  final DateTime capturedAt;
}

class EvidenceService {
  EvidenceService({ImagePicker? picker}) : _picker = picker ?? ImagePicker();

  final ImagePicker _picker;
  final Api _api = Api.instance;

  /// Toma una foto con la cámara, la sube al Worker y devuelve su hash.
  /// Devuelve null si el usuario cancela.
  Future<CapturedEvidence?> captureForTask({required EvidenceType type}) async {
    final file = await _picker.pickImage(
      source: ImageSource.camera,
      imageQuality: 70,
      maxWidth: 1280,
    );
    if (file == null) return null;

    final capturedAt = DateTime.now();
    final raw = await file.readAsBytes();
    final stamped = _watermark(raw, capturedAt);
    final localHash = sha256.convert(stamped).toString();
    final data = await _api.postBytes('/evidence', stamped, 'image/jpeg')
        as Map<String, dynamic>;
    final hash = data['hash'] as String? ?? localHash;

    return CapturedEvidence(type: type, hash: hash, capturedAt: capturedAt);
  }

  /// Estampa la fecha/hora sobre la foto (marca de agua anti-fraude).
  /// Si algo falla al decodificar, devuelve la imagen original.
  Uint8List _watermark(Uint8List bytes, DateTime when) {
    final decoded = img.decodeImage(bytes);
    if (decoded == null) return bytes;
    final stamp = '${formatDateTime(when)}  ·  ${when.year}';
    final font = img.arial24;
    final barH = 34;
    // Franja oscura semitransparente al pie + texto blanco.
    img.fillRect(
      decoded,
      x1: 0,
      y1: decoded.height - barH,
      x2: decoded.width,
      y2: decoded.height,
      color: img.ColorRgba8(0, 0, 0, 150),
    );
    img.drawString(
      decoded,
      stamp,
      font: font,
      x: 8,
      y: decoded.height - barH + 4,
      color: img.ColorRgb8(255, 255, 255),
    );
    return img.encodeJpg(decoded, quality: 80);
  }
}
