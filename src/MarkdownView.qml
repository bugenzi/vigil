import QtQuick

// A reply in Markdown: text parts are selectable rich text, fenced code
// blocks get their own box with a Copy button.
Column {
    id: view
    property string markdown: ""
    spacing: Style.gap

    Repeater {
        model: Style.splitMarkdown(view.markdown)
        delegate: Loader {
            id: part
            required property var modelData
            width: view.width
            sourceComponent: modelData.kind === "code" ? codePart : textPart

            Component {
                id: textPart
                SelectableText {
                    width: view.width
                    textFormat: TextEdit.MarkdownText
                    text: Style.calmMarkdown(part.modelData.text)
                }
            }
            Component {
                id: codePart
                CodeBlock {
                    width: view.width
                    lang: part.modelData.lang
                    code: part.modelData.text
                }
            }
        }
    }
}
