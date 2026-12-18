TARGET = harbour-klangfaenger

CONFIG += sailfishapp c++11
QT += quick network dbus

QMAKE_LFLAGS += -rdynamic

SOURCES += src/harbour-klangfaenger.cpp \
    src/backend.cpp \
    src/denoinstaller.cpp \
    src/sharereceiver.cpp \
    src/filejobs.cpp \
    src/fileops.cpp

HEADERS += src/backend.h \
    src/denoinstaller.h \
    src/sharereceiver.h \
    src/filejobs.h \
    src/fileops.h

DISTFILES += qml/harbour-klangfaenger.qml \
    qml/cover/CoverPage.qml \
    qml/pages/*.qml \
    qml/components/*.qml \
    backend/klangfaenger.py \
    rpm/harbour-klangfaenger.spec \
    harbour-klangfaenger.desktop \
    io.github.trullof.harbour-klangfaenger.service

SAILFISHAPP_ICONS = 86x86 108x108 128x128 172x172
