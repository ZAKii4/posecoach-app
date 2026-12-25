/// A camera error said to the user: what happened, what to do, and whether the iOS settings
/// or a new attempt can help. Never a raw exception.
library;

import 'package:camera/camera.dart' show CameraException;

class CameraProblem {
  const CameraProblem(this.title, this.advice, {this.openSettings = false});

  final String title, advice;

  /// The fix is in Réglages iOS > PoseCoach (permission); otherwise "Réessayer".
  final bool openSettings;
}

CameraProblem cameraProblem(Object error) {
  final code = error is CameraException ? error.code : '';
  return switch (code) {
    'CameraAccessDenied' ||
    'CameraAccessDeniedWithoutPrompt' => const CameraProblem(
      'Caméra non autorisée',
      'PoseCoach a besoin de la caméra pour voir vos mouvements. Aucune image '
          'n’est enregistrée ni envoyée. Dans Réglages, activez « Caméra ».',
      openSettings: true,
    ),
    'CameraAccessRestricted' => const CameraProblem(
      'Caméra bloquée sur cet iPhone',
      'Un contrôle parental ou un profil d’entreprise interdit la caméra : '
          'voir Réglages > Temps d’écran.',
      openSettings: true,
    ),
    'noBackCamera' || 'noFrontCamera' => const CameraProblem(
      'Caméra introuvable',
      'Cet appareil n’a pas la caméra demandée. Essayez l’autre caméra.',
    ),
    _ => const CameraProblem(
      'La caméra ne répond pas',
      'Une autre app l’utilise peut-être (appel vidéo, Appareil photo). '
          'Fermez-la, puis réessayez.',
    ),
  };
}
