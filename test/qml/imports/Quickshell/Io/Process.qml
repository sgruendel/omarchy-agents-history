import QtQuick

// Never runs anything: tests write the output and end it themselves.
QtObject {
  property var command: []
  property bool running: false
  property QtObject stdout: null
  signal exited(int exitCode)
}
