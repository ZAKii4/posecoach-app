/// Portrait everywhere, landscape only on the screens that are laid out for it. Screens
/// stack up (a new page starts before the old one is disposed): the last one wins.
library;

import 'package:flutter/services.dart';

const _portrait = [DeviceOrientation.portraitUp];
const _landscape = [
  DeviceOrientation.landscapeLeft,
  DeviceOrientation.landscapeRight,
];

class OrientationScope {
  /// Lets the screen turn, until [release].
  OrientationScope() {
    _scopes.add(this);
    _apply();
  }

  static final _scopes = <OrientationScope>[];
  List<DeviceOrientation> _allowed = const [..._portrait, ..._landscape];

  static void _apply() => SystemChrome.setPreferredOrientations(
    _scopes.isEmpty ? _portrait : _scopes.last._allowed,
  );

  /// Keeps the screen as it is held now: a set must not turn halfway.
  void lock({required bool landscape}) {
    _allowed = landscape ? _landscape : _portrait;
    _apply();
  }

  void release() {
    if (_scopes.remove(this)) _apply();
  }
}
