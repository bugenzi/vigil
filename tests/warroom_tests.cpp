// Runs every test class; each lives in its own header so separate areas
// (git, Claude logs, theme) can grow without touching each other.
#include <QGuiApplication>
#include <QtTest>

#include "claude_tests.h"
#include "core_tests.h"
#include "repo_tests.h"

int main(int argc, char *argv[]) {
    QGuiApplication app(argc, argv);
    int status = 0;
    { CoreTests t; status |= QTest::qExec(&t, argc, argv); }
    { RepoTests t; status |= QTest::qExec(&t, argc, argv); }
    { ClaudeTests t; status |= QTest::qExec(&t, argc, argv); }
    return status;
}
