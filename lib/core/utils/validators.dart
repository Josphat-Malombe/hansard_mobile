abstract final class Validators {
  static String? email(String? value) {
    final email = value?.trim() ?? '';
    if (email.isEmpty) return 'Enter your email address.';
    if (email.length > 254 ||
        !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email)) {
      return 'Enter a valid email address.';
    }
    return null;
  }

  static String? password(String? value) => value == null || value.isEmpty
      ? 'Enter your password.'
      : value.length > 1024
      ? 'Password is too long.'
      : null;
  static String? newPassword(String? value) => (value?.length ?? 0) < 12
      ? 'Use at least 12 characters.'
      : password(value);
}
