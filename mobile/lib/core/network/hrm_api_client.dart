import 'dart:async';
import 'dart:convert';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

class ApiFailure implements Exception {
  const ApiFailure(this.message, {this.statusCode});
  final String message;
  final int? statusCode;
}

class HrmApiClient {
  HrmApiClient({
    http.Client? client,
    String? baseUrl,
    Future<String?> Function()? tokenProvider,
  }) : _client = client ?? http.Client(),
       _baseUrl = baseUrl ?? defaultUrl,
       _tokenProvider =
           tokenProvider ??
           (() async => FirebaseAuth.instance.currentUser?.getIdToken());
  static String get defaultUrl {
    const configured = String.fromEnvironment('HRM_API_BASE_URL');
    if (configured.isNotEmpty) return configured;
    return !kIsWeb && defaultTargetPlatform == TargetPlatform.android
        ? 'http://10.0.2.2:8000'
        : 'http://localhost:8000';
  }

  final http.Client _client;
  final String _baseUrl;
  final Future<String?> Function() _tokenProvider;
  void close() => _client.close();
  Future<Map<String, dynamic>> request(
    String method,
    String path, {
    Object? body,
    Uint8List? bytes,
    String? pageToken,
  }) async {
    try {
      final token = await _tokenProvider();
      if (token == null) {
        throw const ApiFailure(
          'Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.',
        );
      }
      final uri = Uri.parse('$_baseUrl$path').replace(
        queryParameters: pageToken == null ? null : {'page_token': pageToken},
      );
      final request = http.Request(method, uri)
        ..headers.addAll({
          'Authorization': 'Bearer $token',
          'Content-Type': bytes == null
              ? 'application/json'
              : 'application/octet-stream',
        });
      if (body != null) request.body = jsonEncode(body);
      if (bytes != null) request.bodyBytes = bytes;
      final timeout = Duration(seconds: bytes == null ? 30 : 120);
      final response = await http.Response.fromStream(
        await _client.send(request).timeout(timeout),
      ).timeout(timeout);
      final data =
          jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      if (response.statusCode >= 400) {
        throw ApiFailure(
          data['detail'] is String
              ? data['detail'] as String
              : 'Thông tin không hợp lệ. Vui lòng kiểm tra và thử lại.',
          statusCode: response.statusCode,
        );
      }
      return data;
    } on ApiFailure {
      rethrow;
    } on TimeoutException {
      throw const ApiFailure('Máy chủ phản hồi chậm. Vui lòng thử lại.');
    } catch (_) {
      throw const ApiFailure('Không thể kết nối dịch vụ. Vui lòng thử lại.');
    }
  }

  Future<Uint8List> download(String path) async {
    try {
      final token = await _tokenProvider();
      if (token == null) throw const ApiFailure('Vui lòng đăng nhập lại.');
      final response = await _client
          .get(
            Uri.parse('$_baseUrl$path'),
            headers: {'Authorization': 'Bearer $token'},
          )
          .timeout(const Duration(seconds: 60));
      if (response.statusCode >= 400) {
        final data = jsonDecode(utf8.decode(response.bodyBytes));
        throw ApiFailure(
          data['detail'] is String
              ? data['detail'] as String
              : 'Chưa thể tải ảnh.',
          statusCode: response.statusCode,
        );
      }
      return response.bodyBytes;
    } on ApiFailure {
      rethrow;
    } catch (_) {
      throw const ApiFailure('Chưa thể tải ảnh. Vui lòng thử lại.');
    }
  }
}
