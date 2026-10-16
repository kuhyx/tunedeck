import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:tunedeck_backend/tunedeck_backend.dart';

/// [Transport] for the web build: `POST /api/call {method, params}` to the
/// desktop wrapper (`desktop/tunedeck_desktop`), same origin, authenticated
/// with the launch token in `X-Tunedeck-Token`.
///
/// Like the MethodChannel transport it returns the core's error envelope
/// instead of throwing; HTTP or network failures become an `internal` or
/// `network` envelope.
class HttpTransport implements Transport {
  /// Posts to [endpoint] (normally `<origin>/api/call`) with [token].
  new({required this.endpoint, required this.token, http.Client? client})
    : _client = client ?? http.Client();

  /// Header the wrapper checks on every API call.
  static const String tokenHeader = 'X-Tunedeck-Token';

  /// Absolute URL of the wrapper's API endpoint.
  final Uri endpoint;

  /// The per-launch token from the `#token=` fragment.
  final String token;

  final http.Client _client;

  @override
  Future<Json> call(String method, Json params) async {
    final http.Response response;
    try {
      response = await _client.post(
        endpoint,
        headers: {'Content-Type': 'application/json', tokenHeader: token},
        body: jsonEncode({'method': method, 'params': params}),
      );
    } on http.ClientException catch (e) {
      return _error('network', e.message);
    }
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is Json) return decoded;
    } on FormatException {
      // Falls through to the HTTP-status envelope below.
    }
    return _error('internal', 'HTTP ${response.statusCode} from $endpoint');
  }

  static Json _error(String code, String message) => {
    'error': {'code': code, 'message': message},
  };
}
