import 'package:civiclens/core/utils/validators.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Validators.fullName', () {
    test('rejects empty and whitespace', () {
      expect(Validators.fullName(null), isNotNull);
      expect(Validators.fullName('   '), isNotNull);
    });

    test('rejects too short or too long names', () {
      expect(Validators.fullName('A'), isNotNull);
      expect(Validators.fullName('A' * 61), isNotNull);
    });

    test('accepts valid names', () {
      expect(Validators.fullName('Aarav Shrestha'), isNull);
      expect(Validators.fullName('  Prayas  '), isNull);
    });
  });

  group('Validators.email', () {
    test('rejects empty email', () {
      expect(Validators.email(''), 'Enter your email');
      expect(Validators.email('   '), 'Enter your email');
    });

    test('rejects malformed email', () {
      expect(Validators.email('not-an-email'), 'Enter a valid email address');
      expect(Validators.email('user@domain'), 'Enter a valid email address');
      expect(Validators.email('user @domain.com'), 'Enter a valid email address');
    });

    test('accepts valid email', () {
      expect(Validators.email('aarav@civiclens.np'), isNull);
      expect(Validators.email(' aarav.s@email.com '), isNull);
    });
  });

  group('Validators.loginPassword', () {
    test('rejects empty password', () {
      expect(Validators.loginPassword(null), 'Enter your password');
      expect(Validators.loginPassword(''), 'Enter your password');
    });

    test('accepts any non-empty password without strength checks', () {
      expect(Validators.loginPassword('1234'), isNull);
      expect(Validators.loginPassword('legacy'), isNull);
    });
  });

  group('Validators.password', () {
    test('rejects empty password', () {
      expect(Validators.password(''), isNotNull);
    });

    test('rejects weak passwords', () {
      const expected = 'Use at least 8 characters with letters and numbers';
      expect(Validators.password('abc123'), expected);
      expect(Validators.password('abcdefgh'), expected);
      expect(Validators.password('12345678'), expected);
    });

    test('accepts strong enough passwords', () {
      expect(Validators.password('RoadCare1'), isNull);
      expect(Validators.password('pass1234'), isNull);
    });
  });

  group('Validators.confirmPassword', () {
    test('rejects empty or mismatched confirmation', () {
      expect(Validators.confirmPassword('', 'RoadCare1'), isNotNull);
      expect(
        Validators.confirmPassword('RoadCare2', 'RoadCare1'),
        'Passwords do not match',
      );
    });

    test('accepts matching passwords', () {
      expect(Validators.confirmPassword('RoadCare1', 'RoadCare1'), isNull);
    });
  });
}
