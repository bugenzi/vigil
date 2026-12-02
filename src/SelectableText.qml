import QtQuick

// Text you can select with the mouse and copy (Ctrl+C), in the reading
// font, with roomy lines. Like BodyText, but selectable; a TextEdit has no
// lineHeight, so the backend sets the line spacing on the document.
TextEdit {
    id: field
    property bool code: false
    readOnly: true
    selectByMouse: true
    selectByKeyboard: true
    persistentSelection: false
    activeFocusOnPress: true
    color: Style.text
    selectionColor: Style.tint(theme.accent, 0.35)
    selectedTextColor: Style.text
    font.family: code ? Style.codeFont : Style.uiFont
    font.pixelSize: code ? Style.code : Style.base
    font.letterSpacing: code ? 0 : Style.letterSpacing
    wrapMode: code ? TextEdit.WrapAtWordBoundaryOrAnywhere : TextEdit.Wrap
    textFormat: TextEdit.PlainText
    horizontalAlignment: TextEdit.AlignLeft

    function applySpacing() {
        launcher.spaceLines(field.textDocument, Math.round(Style.lineHeight * 100));
        if (textFormat !== TextEdit.PlainText)
            launcher.colorLinks(field.textDocument, Style.link);
    }
    onTextChanged: applySpacing()
    onTextFormatChanged: applySpacing()
    Component.onCompleted: applySpacing()
    Connections {
        target: Style
        function onLineHeightChanged() { field.applySpacing() }
        function onLinkChanged() { field.applySpacing() }
    }

    onLinkActivated: link => Qt.openUrlExternally(link)
    // A hand over links, an I-beam over text, so it is clear what clicking does.
    HoverHandler {
        cursorShape: field.hoveredLink ? Qt.PointingHandCursor : Qt.IBeamCursor
    }
}
