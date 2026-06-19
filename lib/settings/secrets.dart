import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Thin wrapper over platform secure storage for the user's own Gemini API key
/// plus their model/voice picks. No key is ever bundled — the user supplies it.
class Secrets {
  const Secrets();

  static const FlutterSecureStorage _storage = FlutterSecureStorage();

  static const _kApiKey = 'gemini_api_key';
  static const _kModel = 'gemini_model';
  static const _kVoice = 'gemini_voice';

  Future<String?> apiKey() => _storage.read(key: _kApiKey);
  Future<void> setApiKey(String value) =>
      _storage.write(key: _kApiKey, value: value);
  Future<void> clearApiKey() => _storage.delete(key: _kApiKey);
  Future<bool> hasApiKey() async => (await apiKey())?.isNotEmpty ?? false;

  Future<String?> model() => _storage.read(key: _kModel);
  Future<void> setModel(String value) =>
      _storage.write(key: _kModel, value: value);

  Future<String?> voice() => _storage.read(key: _kVoice);
  Future<void> setVoice(String value) =>
      _storage.write(key: _kVoice, value: value);
}
