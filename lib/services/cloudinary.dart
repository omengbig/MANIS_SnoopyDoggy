import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

const _envCloudName = String.fromEnvironment('CLOUDINARY_CLOUD_NAME');
const _envUploadPreset = String.fromEnvironment('CLOUDINARY_UPLOAD_PRESET');

/// A photo stored in Cloudinary.
class UploadedPhoto {
  const UploadedPhoto({required this.url, required this.publicId});

  /// HTTPS delivery URL (`designs.image_url`).
  final String url;

  /// Cloudinary's id for the asset (`designs.cloudinary_public_id`).
  final String publicId;
}

/// The photo service refused the photo; its own reply is only logged (D15).
class PhotoUploadException implements Exception {
  const PhotoUploadException();

  @override
  String toString() =>
      "Couldn't upload the photo. Try again, or remove the photo.";
}

/// Uploads nail result photos (FR-11, UI-04).
abstract interface class PhotoUploader {
  /// False when the app was built without the Cloudinary keys.
  bool get isConfigured;

  /// Throws on any failure; nothing is saved in that case.
  Future<UploadedPhoto> upload(Uint8List bytes, {required String fileName});
}

/// Cloudinary Upload API with an unsigned upload preset, so no API secret is
/// ever in the app. The preset decides the folder and allowed formats.
class CloudinaryUploader implements PhotoUploader {
  CloudinaryUploader({
    http.Client? client,
    this.cloudName = _envCloudName,
    this.uploadPreset = _envUploadPreset,
  }) : _client = client ?? http.Client();

  final http.Client _client;
  final String cloudName, uploadPreset;

  @override
  bool get isConfigured => cloudName.isNotEmpty && uploadPreset.isNotEmpty;

  @override
  Future<UploadedPhoto> upload(
    Uint8List bytes, {
    required String fileName,
  }) async {
    if (!isConfigured) {
      throw StateError(
        'Photo upload is not set up: add CLOUDINARY_CLOUD_NAME and '
        'CLOUDINARY_UPLOAD_PRESET to env.json.',
      );
    }
    final request =
        http.MultipartRequest(
            'POST',
            Uri.https('api.cloudinary.com', '/v1_1/$cloudName/image/upload'),
          )
          ..fields['upload_preset'] = uploadPreset
          ..files.add(
            http.MultipartFile.fromBytes('file', bytes, filename: fileName),
          );
    final response = await http.Response.fromStream(
      await _client.send(request).timeout(const Duration(seconds: 60)),
    );
    final body = _json(response.body);
    if (response.statusCode != 200) {
      final message = switch (body['error']) {
        {'message': final String m} => m,
        _ => 'HTTP ${response.statusCode}',
      };
      debugPrint('Cloudinary refused the photo: $message');
      throw const PhotoUploadException();
    }
    final url = body['secure_url'], publicId = body['public_id'];
    if (url is! String || publicId is! String) {
      throw const PhotoUploadException();
    }
    return UploadedPhoto(url: url, publicId: publicId);
  }

  static Map<String, dynamic> _json(String raw) {
    try {
      return switch (jsonDecode(raw)) {
        final Map<String, dynamic> m => m,
        _ => const {},
      };
    } on FormatException {
      return const {};
    }
  }
}

/// In mock mode: pretends to upload, so the whole flow works offline.
class MockPhotoUploader implements PhotoUploader {
  final uploads = <String>[];

  @override
  bool get isConfigured => true;

  @override
  Future<UploadedPhoto> upload(
    Uint8List bytes, {
    required String fileName,
  }) async {
    uploads.add(fileName);
    final id = 'mock/${uploads.length}';
    return UploadedPhoto(url: 'https://example.com/$id.jpg', publicId: id);
  }
}

/// Reads a picked photo from disk; tests swap it, as their paths are fake.
final readPhotoBytesProvider = Provider<Future<Uint8List> Function(String)>(
  (ref) =>
      (path) => File(path).readAsBytes(),
);

final photoUploaderProvider = Provider<PhotoUploader>(
  (ref) => MockPhotoUploader(),
);
