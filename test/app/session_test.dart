import 'package:child_goal/app/session.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Session', () {
    test('rol parent/tutor cuenta como gestor', () {
      const p = Session(uid: 'u1', role: 'parent', familyId: 'casa');
      const t = Session(uid: 'u2', role: 'tutor', familyId: 'casa');
      expect(p.isParentOrTutor, true);
      expect(t.isParentOrTutor, true);
      expect(p.isChild, false);
    });

    test('rol child', () {
      const c = Session(uid: 'u3', role: 'child', familyId: 'casa');
      expect(c.isChild, true);
      expect(c.isParentOrTutor, false);
    });
  });
}
