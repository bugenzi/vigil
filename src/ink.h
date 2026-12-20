#pragma once

#include <QList>
#include <QObject>
#include <QString>
#include <QVariantList>
#include <QVariantMap>

// A little colour, used with restraint: what kind of step a tool call is
// (run, edit, read, agent, web, skill), plain colouring for commands and
// code, and short chips for ids. Colour only ever marks what kind of thing
// a line is, and always sits beside a word or a shape.
class Ink : public QObject {
    Q_OBJECT

public:
    using QObject::QObject;

    // A tool's kind: "run" (Bash), "edit" (Edit, Write), "read" (Read,
    // Grep, Glob), "agent" (Agent, Task, SendMessage, Task* tools), "web"
    // (WebFetch, WebSearch), "skill", or "other".
    Q_INVOKABLE static QString kindOf(const QString &tool);
    // The plain word shown beside the colour: "Run", "Edit", "Search", …
    Q_INVOKABLE static QString wordFor(const QString &tool);
    // A small shape per kind, drawn in the code font: "$" for run, …
    Q_INVOKABLE static QString glyphFor(const QString &kind);

    // `text` cut into plain parts and ids (uuids, hex hashes of 7 or more
    // with a digit and a letter, "toolu_…"/"msg_…"-style ids), in order:
    // [{text, id (bool)}]. Lets an id show as a short chip.
    Q_INVOKABLE static QVariantList splitIds(const QString &text);

    // One coloured piece of code.
    struct Token {
        QString role;  // "keyword", "string", "comment", "number", or "" (plain)
        QString text;
    };
    // `code` in pieces for `lang` (sh, bash, js, ts, py, c, cpp, qml, json,
    // md, and their usual aliases). An unknown language is one plain piece.
    // The pieces always join back to `code`.
    static QList<Token> tokens(const QString &code, const QString &lang);
    // True when `lang` is one `tokens` knows.
    Q_INVOKABLE static bool knows(const QString &lang);
    // `code` as rich text for a TextEdit, coloured by role; `colors` maps
    // keyword, string, comment and number to colours. Comments are italic.
    Q_INVOKABLE static QString highlight(const QString &code, const QString &lang, const QVariantMap &colors);
    // A shell command as rich text: the program's name in `colors.name`,
    // flags in `colors.flag`, quoted strings and paths in `colors.string`,
    // the rest plain. Uses <font> tags, so it works as StyledText too.
    Q_INVOKABLE static QString command(const QString &cmd, const QVariantMap &colors);
    // Same, as pieces with roles "name", "flag", "string" or "" (tests).
    static QList<Token> commandTokens(const QString &cmd);
};
