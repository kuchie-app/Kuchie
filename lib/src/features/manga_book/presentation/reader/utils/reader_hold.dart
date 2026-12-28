import 'dart:ui';

/// Something of the phone's that the reader changes while it is open, given
/// back when the last one that asked for it lets go.
///
/// The next one asks before the one it replaces lets go: a chapter's reader is
/// taken down only once the next chapter's has slid in, and a hook cleans up
/// after the new effect ran.
class ReaderHold {
  int _holders = 0;

  VoidCallback take(VoidCallback giveBack) {
    _holders++;
    return () {
      if (--_holders == 0) giveBack();
    };
  }
}
