/// Cliente HTTP del Worker de Cloudflare. Guarda el JWT y la sesión, y expone
/// helpers JSON. Es la única vía por la que el cliente habla con el backend.
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../app/session.dart';

class ApiException implements Exception {
  ApiException(this.message);
  final String message;
  @override
  String toString() => message;
}

class Api {
  Api._();
  static final Api instance = Api._();

  /// URL del Worker. Por defecto apunta al Worker desplegado. Para usar el
  /// `wrangler dev` local, pásala con (Android emulator usa 10.0.2.2):
  ///   flutter run --dart-define=API_BASE=http://10.0.2.2:8787
  static const String baseUrl = String.fromEnvironment(
    'API_BASE',
    defaultValue: 'https://child-goal.jyara.workers.dev',
  );

  String? _token;
  final ValueNotifier<Session?> session = ValueNotifier<Session?>(null);

  String? get token => _token;

  Map<String, String> get _headers => {
        'Content-Type': 'application/json',
        if (_token != null) 'Authorization': 'Bearer $_token',
      };

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    _token = p.getString('token');
    final role = p.getString('role');
    final fam = p.getString('familyId');
    final uid = p.getString('uid');
    if (_token != null && role != null && fam != null && uid != null) {
      session.value = Session(uid: uid, role: role, familyId: fam);
    }
  }

  Future<void> login({
    required String familyId,
    required String profileId,
    required String pin,
  }) async {
    final data = await postJson('/verifyPin', {
      'familyId': familyId,
      'profileId': profileId,
      'pin': pin,
    });
    _token = data['token'] as String;
    final s = Session(
      uid: data['uid'] as String,
      role: data['role'] as String,
      familyId: data['familyId'] as String,
    );
    final p = await SharedPreferences.getInstance();
    await p.setString('token', _token!);
    await p.setString('role', s.role);
    await p.setString('familyId', s.familyId);
    await p.setString('uid', s.uid);
    session.value = s;
  }

  Future<void> logout() async {
    _token = null;
    final p = await SharedPreferences.getInstance();
    await p.clear();
    session.value = null;
  }

  Future<dynamic> getJson(String path) async {
    final r = await http.get(Uri.parse('$baseUrl$path'), headers: _headers);
    return _handle(r);
  }

  Future<dynamic> postJson(String path, Object body) async {
    final r = await http.post(
      Uri.parse('$baseUrl$path'),
      headers: _headers,
      body: jsonEncode(body),
    );
    return _handle(r);
  }

  Future<dynamic> putJson(String path, Object body) async {
    final r = await http.put(
      Uri.parse('$baseUrl$path'),
      headers: _headers,
      body: jsonEncode(body),
    );
    return _handle(r);
  }

  Future<dynamic> postBytes(String path, Uint8List bytes, String contentType) async {
    final r = await http.post(
      Uri.parse('$baseUrl$path'),
      headers: {
        'Content-Type': contentType,
        if (_token != null) 'Authorization': 'Bearer $_token',
      },
      body: bytes,
    );
    return _handle(r);
  }

  dynamic _handle(http.Response r) {
    final data = r.body.isNotEmpty ? jsonDecode(r.body) : null;
    if (r.statusCode >= 200 && r.statusCode < 300) return data;
    final msg = (data is Map && data['error'] != null)
        ? data['error'] as String
        : 'Error ${r.statusCode}';
    throw ApiException(msg);
  }
}
