import QtQuick

QtObject {
  property bool waitForEnd: false
  property string text: ""
  // Holds for ASCII, which is all bin/history writes.
  readonly property var data: ({ byteLength: text.length })
  signal streamFinished()
}
