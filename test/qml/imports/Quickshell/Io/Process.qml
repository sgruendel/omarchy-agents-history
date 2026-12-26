import QtQuick

// Never runs anything: tests write the output and end it themselves. Like the
// real one, it has to be started again after it exits.
QtObject {
  property var command: []
  property bool running: false
  property QtObject stdout: null
  signal exited(int exitCode)
  onExited: running = false
}
