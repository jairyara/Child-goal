/// Sesión autenticada: identidad mínima derivada de los custom claims del token.
library;

class Session {
  const Session({
    required this.uid,
    required this.role,
    required this.familyId,
  });

  final String uid;
  final String role; // 'parent' | 'tutor' | 'child'
  final String familyId;

  bool get isParentOrTutor => role == 'parent' || role == 'tutor';
  bool get isChild => role == 'child';
}
