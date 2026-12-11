class AuthFailure implements Exception {
  const AuthFailure(this.code, {this.statusCode});

  final String code;
  final int? statusCode;
}
