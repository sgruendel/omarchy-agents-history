pragma Singleton
import QtQuick

QtObject {
  function shellQuote(text) { return "'" + text + "'" }
}
