import QtQuick

QtObject {
    property bool active: false
    property string icon: ""
    property string text: ""
    property string tone: "neutral"
    property bool brief: false
    // False until the backend's first result is in: what that result already
    // says is the baseline and no change to announce.
    property bool ready: true
    signal clicked()
}
