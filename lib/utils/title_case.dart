/// Capitalizes the first letter of every word (after a space or hyphen):
/// "my favorite sci-fi series" → "My Favorite Sci-Fi Series". Other letters
/// are left as typed, so "ONE PIECE" and "JoJo" stay.
String titleCase(String s) => s.replaceAllMapped(
    RegExp(r'(^|[\s\-])(\p{L})', unicode: true),
    (m) => '${m[1]}${m[2]!.toUpperCase()}');
