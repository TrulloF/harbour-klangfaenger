TARGET = harbour-klangfaenger

CONFIG += sailfishapp c++11
QT += quick network

QMAKE_LFLAGS += -rdynamic

SOURCES += src/harbour-klangfaenger.cpp \
    src/backend.cpp \
    src/denoinstaller.cpp

HEADERS += src/backend.h \
    src/denoinstaller.h

DISTFILES += qml/harbour-klangfaenger.qml \
    qml/cover/CoverPage.qml \
    qml/pages/*.qml \
    backend/klangfaenger.py \
    rpm/harbour-klangfaenger.spec \
    harbour-klangfaenger.desktop

SAILFISHAPP_ICONS = 86x86 108x108 128x128 172x172
