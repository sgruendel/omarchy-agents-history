import QtQuick

// Never loads its content: HistoryView.qml is not part of these tests.
Item {
  property Item anchorItem: null
  property var bar: null
  property var owner: null
  property bool open: false
  property real contentWidth: 0
  property real contentHeight: 0
  property var focusTarget: null
  property var loadedContent: null
  property Component content: null
  function fittedContentWidth(width) { return width }
  function cappedContentHeight(height) { return height }
}
