import '../../../core/network/api_client.dart';

class Admin {
  const Admin({required this.id, required this.email});

  factory Admin.fromJson(Object? json) {
    final map = json! as Map;
    return Admin(id: map['id'] as String, email: map['email'] as String);
  }

  final String id;
  final String email;
}

class AuthApi {
  const AuthApi(this._client);

  final ApiClient _client;

  Future<({String token, Admin admin})> login(String email, String password) async {
    final response = await _client.post('/auth/login', (data) {
      final map = data! as Map;
      return (token: map['token'] as String, admin: Admin.fromJson(map['admin']));
    }, body: {'email': email, 'password': password});
    return response.data;
  }

  /// The signed-in admin. Throws with status 401 if the stored token is no longer accepted.
  Future<Admin> me() async => (await _client.get('/auth/me', (data) => Admin.fromJson((data! as Map)['admin']))).data;

  Future<void> logout() => _client.post('/auth/logout', (data) => null);
}
