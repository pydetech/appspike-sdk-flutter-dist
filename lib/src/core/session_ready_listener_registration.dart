class SessionReadyListenerRegistration {
  SessionReadyListenerRegistration(this._onRemove);

  final void Function() _onRemove;
  bool _removed = false;

  void remove() {
    if (_removed) return;
    _removed = true;
    _onRemove();
  }
}
