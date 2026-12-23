import 'dart:isolate';
import 'dart:ui' show IsolateNameServer;

/// An in-process nudge only; SQLite is authoritative. When the main engine
/// is absent the next launch/resume reads the database in the usual way.
class WidgetCommitSignal {
  static const _name = 'qdone.widget.committed.v1';
  final ReceivePort _port = ReceivePort();
  bool _registered = false;

  void listen(void Function() onCommitted) {
    _registered = IsolateNameServer.registerPortWithName(_port.sendPort, _name);
    _port.listen((_) => onCommitted());
  }

  static void notify() => IsolateNameServer.lookupPortByName(_name)?.send(1);

  void close() {
    if (_registered) IsolateNameServer.removePortNameMapping(_name);
    _port.close();
  }
}
