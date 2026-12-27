// Runs every test class; each lives in its own header so separate areas
// (git, Claude logs, theme) can grow without touching each other.
#include <QGuiApplication>
#include <QStandardPaths>
#include <QtTest>

#include "activity_tests.h"
#include "chatlist_tests.h"
#include "usage_tests.h"
#include "ink_tests.h"
#include "claude_tests.h"
#include "core_tests.h"
#include "repo_tests.h"

int main(int argc, char *argv[]) {
    QGuiApplication app(argc, argv);
    // Keeps state files (which chats you've read) out of your real home.
    QStandardPaths::setTestModeEnabled(true);
    int status = 0;
    { CoreTests t; status |= QTest::qExec(&t, argc, argv); }
    { RepoTests t; status |= QTest::qExec(&t, argc, argv); }
    { ClaudeTests t; status |= QTest::qExec(&t, argc, argv); }
    { ActivityTests t; status |= QTest::qExec(&t, argc, argv); }
    { ChatListTests t; status |= QTest::qExec(&t, argc, argv); }
    { UsageTests t; status |= QTest::qExec(&t, argc, argv); }
    { InkTests t; status |= QTest::qExec(&t, argc, argv); }
    return status;
}
