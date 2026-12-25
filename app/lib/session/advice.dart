/// Short coaching sentences for the closed error codes (French, spoken or shown).
library;

const advice = <String, String>{
  'depth': 'Descendez plus bas.',
  'trunk': 'Gardez le buste plus droit.',
  'knees_in': 'Gardez les genoux alignés avec les pieds.',
  'rom_top': 'Tendez complètement les bras en haut.',
  'rom_bottom': 'Descendez plus bas, jusqu’à 90° au coude.',
  'landing_stiff': 'Amortissez la réception, genoux fléchis.',
};

/// The sentence for the first known code, or null if the list has none.
String? adviceFor(List<String> codes) {
  for (final code in codes) {
    final sentence = advice[code];
    if (sentence != null) return sentence;
  }
  return null;
}
