/// Turning a geocoded place name into one of OUR reference rows.
///
/// Addresses are stored by id -- `state_id`, `lga_id` -- so a detected
/// location is useless until its names have been resolved to rows in the
/// backend's own country/state/LGA lists. That resolution is pure string
/// work, and it is the step most likely to be subtly wrong, so it lives
/// here on its own where it can be tested rather than inside a controller.
library;

/// Strips the administrative noise a geocoder adds.
///
/// "Akwa Ibom State" and "Akwa Ibom" are the same place; so are "Uyo Local
/// Government Area" and "Uyo". Without this, matching fails on almost
/// every Nigerian location, because the phone's geocoder and our tables
/// spell the same place differently.
String bareName(String value) {
  var out = value.toLowerCase();
  for (final noise in const [
    'local government area',
    'area council',
    'municipal council',
    'municipality',
    ' l.g.a',
    ' lga',
    ' state',
    ' province',
    ' district',
  ]) {
    out = out.replaceAll(noise, ' ');
  }
  return out
      .replaceAll(RegExp(r'[^a-z0-9 ]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

/// Finds the reference row a detected name refers to.
///
/// [candidates] are tried in order of trustworthiness, because a geocoder
/// rarely labels the LGA as such: it returns a locality ("Ewet Housing
/// Estate") that sits inside one. Every part of the detected address is
/// therefore worth trying, not just the city field.
///
/// Exact matches across ALL candidates are preferred before any
/// containment match is considered -- otherwise a vague early candidate
/// can claim the wrong row while a later one had an exact hit.
T? matchPlace<T>(
  List<T> rows,
  String Function(T) nameOf,
  List<String> candidates,
) {
  for (final candidate in candidates) {
    final target = bareName(candidate);
    if (target.isEmpty) continue;
    for (final row in rows) {
      if (bareName(nameOf(row)) == target) return row;
    }
  }
  for (final candidate in candidates) {
    final target = bareName(candidate);
    // Two-letter fragments match far too much to be worth guessing on.
    if (target.length < 3) continue;
    for (final row in rows) {
      final name = bareName(nameOf(row));
      if (name.length < 3) continue;
      if (name.contains(target) || target.contains(name)) return row;
    }
  }
  return null;
}
