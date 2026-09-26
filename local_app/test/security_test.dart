import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/security.dart';

void main() {
  test('new PIN policy requires exactly six digits', () {
    expect(PinSecurity.isValidNewPin('123456'),true);
    expect(PinSecurity.isValidNewPin('1234'),false);
    expect(PinSecurity.isValidNewPin('1234567'),false);
    expect(PinSecurity.isValidNewPin('12345a'),false);
  });


  test('Argon2id PIN verifier accepts correct PIN and rejects wrong PIN', () async {
    final salt=PinSecurity.newSalt();
    final hash=await PinSecurity.hashPin('123456',salt);
    expect(await PinSecurity.verify('123456',salt,hash),true);
    expect(await PinSecurity.verify('654321',salt,hash),false);
  });

  test('legacy SHA-256 PIN verifier remains readable for migration', () async {
    final salt=PinSecurity.newSalt();
    final legacy=sha256.convert(utf8.encode('$salt:1234')).toString();
    expect(await PinSecurity.verify(
      '1234',
      salt,
      legacy,
      algorithm:PinSecurity.legacyAlgorithm,
    ),true);
  });
}
