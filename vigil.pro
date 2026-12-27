QT += core gui qml quick quickcontrols2

CONFIG += c++17 release
TARGET = vigil
TEMPLATE = app

HEADERS += \
    src/activity.h \
    src/images.h \
    src/ink.h \
    src/projectmap.h \
    src/chat.h \
    src/chatlist.h \
    src/chats.h \
    src/launcher.h \
    src/repo.h \
    src/sessions.h \
    src/steering.h \
    src/theme.h \
    src/transcript.h \
    src/translator.h \
    src/usage.h \
    src/voice.h

SOURCES += \
    src/main.cpp \
    src/activity.cpp \
    src/images.cpp \
    src/ink.cpp \
    src/projectmap.cpp \
    src/chat.cpp \
    src/chatlist.cpp \
    src/chats.cpp \
    src/launcher.cpp \
    src/repo.cpp \
    src/sessions.cpp \
    src/steering.cpp \
    src/theme.cpp \
    src/transcript.cpp \
    src/translator.cpp \
    src/usage.cpp \
    src/voice.cpp

RESOURCES += src/resources.qrc
