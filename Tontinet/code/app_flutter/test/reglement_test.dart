import 'package:flutter_test/flutter_test.dart';
import 'package:tontinet/collecte.dart';
import 'package:tontinet/reglement.dart';

void main() {
  test('le règlement reprend la tontine et son empreinte est stable', () {
    final t = {'nom': 'Femmes de Zogbo', 'montant': 2000, 'nb_membres': 10};
    final r = reglementDe(t);
    expect(r.texte, contains('Femmes de Zogbo'));
    expect(r.texte, contains('10 membres'));
    expect(r.empreinte, reglementDe(t).empreinte);
    expect(
      reglementDe({...t, 'montant': 5000}).empreinte,
      isNot(r.empreinte),
      reason: 'un autre texte a une autre empreinte',
    );
  });

  test('NPI et téléphone masqués (RG7)', () {
    expect(masquerNpi('1234567890'), '*******890');
    expect(masquerTelephone('0197554433'), '******4433');
  });
}
