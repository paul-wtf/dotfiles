import QtQuick

QtObject {
    property bool active: false
    property string icon: ""
    property string text: ""
    property string tone: "neutral"
    property bool brief: false
    signal clicked()
}
