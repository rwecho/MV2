import 'dart:math';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../errors/failures.dart';

/// Anonymous Imgur upload, used by both composers to host inserted images.
///
/// V2EX has no upload endpoint of its own — the web editor and the legacy
/// .NET/React client post the image to Imgur and paste the returned link
/// (`docs/12` §8). That client shipped a pool of anonymous Client-IDs and
/// picked one at random to spread Imgur's per-id rate limit; the same pool is
/// reused here.
///
/// `POST https://api.imgur.com/3/image` with `Authorization: Client-ID {id}`
/// answers `{success: true, data: {link: "https://i.imgur.com/…"}}`; a
/// rejection carries `data.error`.
class ImgurUploader {
  ImgurUploader({Dio? dio})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 15),
              receiveTimeout: const Duration(seconds: 60),
              // Imgur answers 4xx with a JSON body we parse ourselves.
              validateStatus: (status) => status != null && status < 500,
            ),
          );

  static const String endpoint = 'https://api.imgur.com/3/image';

  /// Legacy anonymous Client-ID pool, rotating to spread the rate limit.
  static const List<String> clientIds = <String>[
    '3107b9ef8b316f3',
    '442b04f26eefc8a',
    '59cfebe717c09e4',
    '60605aad4a62882',
    '6c65ab1d3f5452a',
    '83e123737849aa9',
    '9311f6be1c10160',
    'c4a4a563f698595',
    '81be04b9e4a08ce',
  ];

  final Dio _dio;
  final Random _random = Random();

  String _clientId() => clientIds[_random.nextInt(clientIds.length)];

  /// Uploads [bytes] and resolves to the hosted image URL.
  ///
  /// Throws a [Failure] with a user-facing message on rejection or transport
  /// error so callers can toast it directly.
  Future<String> upload(Uint8List bytes, {String? filename}) async {
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        endpoint,
        data: FormData.fromMap(<String, dynamic>{
          'image': MultipartFile.fromBytes(
            bytes,
            filename: filename ?? 'mv2-image',
          ),
          'type': 'file',
        }),
        options: Options(
          headers: <String, String>{
            'Authorization': 'Client-ID ${_clientId()}',
          },
        ),
      );

      final data = response.data;
      final success = data?['success'];
      if (success == true) {
        final link = (data?['data'] as Map?)?['link']?.toString();
        if (link != null && link.isNotEmpty) return link;
      }
      throw ServerFailure(message: _errorMessage(response.statusCode, data));
    } on DioException catch (error, stackTrace) {
      final response = error.response;
      if (response != null) {
        throw ServerFailure(
          message: _errorMessage(response.statusCode, response.data),
          cause: error,
          stackTrace: stackTrace,
        );
      }
      throw const NetworkFailure(message: '图片上传失败，请检查网络后重试。');
    }
  }

  static String _errorMessage(int? status, Object? body) {
    final data = body is Map ? body['data'] : null;
    final reason =
        (data is Map ? data['error'] : data)?.toString().toLowerCase() ?? '';
    if (status == 429 || reason.contains('rate limit')) {
      return '图片上传过于频繁，请稍后重试。';
    }
    if (status == 413 || reason.contains('too large')) return '图片过大，请压缩后重试。';
    if (status == 415) return '不支持这种图片格式，请换一张图片。';
    return '图片上传失败，请稍后重试。';
  }
}

final imgurUploaderProvider = Provider<ImgurUploader>((ref) => ImgurUploader());
