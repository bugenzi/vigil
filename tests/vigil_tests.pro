QT += core gui quick quickcontrols2 testlib
CONFIG += c++17 testcase
TARGET = vigil_tests
TEMPLATE = app

INCLUDEPATH += ../src

HEADERS += \
    core_tests.h repo_tests.h claude_tests.h \
    ../src/chat.h ../src/chats.h ../src/launcher.h ../src/repo.h ../src/sessions.h \
    ../src/theme.h ../src/transcript.h ../src/translator.h ../src/voice.h
SOURCES += \
    vigil_tests.cpp \
    ../src/chat.cpp ../src/chats.cpp ../src/launcher.cpp ../src/repo.cpp ../src/sessions.cpp \
    ../src/theme.cpp ../src/transcript.cpp ../src/translator.cpp ../src/voice.cpp
