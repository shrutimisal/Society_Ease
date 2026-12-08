import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../storage/session_storage.dart';
import 'api_config.dart';
import 'api_exception.dart';

class ApiClient {
  ApiClient({
    required SessionStorage sessionStorage,
    http.Client? client,
    String? baseUrl,
    this.timeout = const Duration(seconds: 15),
  }) : _sessionStorage = sessionStorage,
       _client = client ?? http.Client(),
       _baseUrl = baseUrl ?? ApiConfig.baseUrl;

  final SessionStorage _sessionStorage;
  final http.Client _client;
  final String _baseUrl;
  final Duration timeout;

  Future<Map<String, dynamic>> get(
    String path, {
    Map<String, String>? queryParameters,
    bool authenticated = true,
  }) {
    return _request(
      'GET',
      path,
      queryParameters: queryParameters,
      authenticated: authenticated,
    );
  }

  Future<Map<String, dynamic>> post(
    String path, {
    Object? body,
    Map<String, String>? queryParameters,
    bool authenticated = true,
  }) {
    return _request(
      'POST',
      path,
      body: body,
      queryParameters: queryParameters,
      authenticated: authenticated,
    );
  }

  Future<Map<String, dynamic>> patch(
    String path, {
    Object? body,
    Map<String, String>? queryParameters,
    bool authenticated = true,
  }) {
    return _request(
      'PATCH',
      path,
      body: body,
      queryParameters: queryParameters,
      authenticated: authenticated,
    );
  }

  Future<Map<String, dynamic>> put(
    String path, {
    Object? body,
    bool authenticated = true,
  }) {
    return _request('PUT', path, body: body, authenticated: authenticated);
  }

  Future<Map<String, dynamic>> delete(
    String path, {
    Object? body,
    bool authenticated = true,
  }) {
    return _request('DELETE', path, body: body, authenticated: authenticated);
  }

  Future<Map<String, dynamic>> _request(
    String method,
    String path, {
    Object? body,
    Map<String, String>? queryParameters,
    required bool authenticated,
  }) async {
    final baseUri = Uri.tryParse(_baseUrl);
    if (baseUri == null || !baseUri.hasScheme || !baseUri.hasAuthority) {
      throw const ApiException(
        message:
            'The backend URL is not configured. Set API_BASE_URL and try again.',
      );
    }
    if (!kDebugMode && baseUri.scheme != 'https') {
      throw const ApiException(
        message: 'Release builds require an HTTPS backend URL.',
      );
    }
    final normalizedBase = _baseUrl.endsWith('/') ? _baseUrl : '$_baseUrl/';
    final normalizedPath = path.startsWith('/') ? path.substring(1) : path;
    final uri = Uri.parse(
      '$normalizedBase$normalizedPath',
    ).replace(queryParameters: queryParameters);
    final headers = <String, String>{'Accept': 'application/json'};

    if (body != null) {
      headers['Content-Type'] = 'application/json';
    }
    if (authenticated) {
      final token = await _sessionStorage.readToken();
      if (token != null && token.isNotEmpty) {
        headers['Authorization'] = 'Bearer $token';
      }
    }

    final request = http.Request(method, uri)..headers.addAll(headers);
    if (body != null) {
      request.body = jsonEncode(body);
    }

    try {
      final streamedResponse = await _client.send(request).timeout(timeout);
      final responseBody = await streamedResponse.stream
          .bytesToString()
          .timeout(timeout);
      return _decodeResponse(streamedResponse.statusCode, responseBody);
    } on TimeoutException {
      throw const ApiException(
        message: 'The request timed out. Check your connection and try again.',
      );
    } on http.ClientException {
      throw const ApiException(
        message:
            'Unable to reach Society Ease. Check the connection and try again.',
      );
    }
  }

  Map<String, dynamic> _decodeResponse(int statusCode, String body) {
    Map<String, dynamic> response;
    try {
      final decoded = body.isEmpty ? <String, dynamic>{} : jsonDecode(body);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Expected a JSON object response.');
      }
      response = decoded;
    } on FormatException {
      throw const ApiException(
        message: 'The server returned an invalid response. Try again later.',
      );
    }

    if (statusCode < 200 || statusCode >= 300 || response['success'] == false) {
      final message = statusCode >= 500
          ? 'The server encountered an error. Try again later.'
          : response['message'] is String
          ? response['message'] as String
          : 'The request could not be completed.';
      throw ApiException(message: message, statusCode: statusCode);
    }

    return response;
  }

  @visibleForTesting
  void close() => _client.close();

  void dispose() => _client.close();
}
