String? validateOptionalPhone(String? value) {
  final phone = (value ?? '').trim();
  if (phone.isEmpty) return null;
  final compact = phone.replaceAll(RegExp(r'[ ().-]'), '');
  final valid = RegExp(r'^(?:[0-9]{7,15}|\+[1-9][0-9]{6,14})$');
  if (phone.length > 32 || !valid.hasMatch(compact)) {
    return 'Enter a phone number with 7–15 digits (country code optional)';
  }
  return null;
}

String? validateOptionalBirthDate(String value) {
  if (value.isEmpty) return null;
  final date = DateTime.tryParse(value);
  if (!RegExp(r'^[0-9]{4}-[0-9]{2}-[0-9]{2}$').hasMatch(value) ||
      date == null ||
      date.toIso8601String().substring(0, 10) != value) {
    return 'Enter a real date in YYYY-MM-DD format';
  }
  final now = DateTime.now().toUtc();
  if (date.year < 1900 ||
      value.compareTo(now.toIso8601String().substring(0, 10)) > 0) {
    return 'Date of birth must be between 1900-01-01 and today';
  }
  return null;
}

String? validateOptionalBirthYear(String value) {
  if (value.isEmpty) return null;
  final year = int.tryParse(value);
  if (!RegExp(r'^[0-9]{4}$').hasMatch(value) ||
      year == null ||
      year < 1900 ||
      year > DateTime.now().toUtc().year) {
    return 'Enter a birth year between 1900 and the current year';
  }
  return null;
}
