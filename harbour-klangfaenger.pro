TARGET = harbour-klangfaenger

CONFIG += sailfishapp c++11
# AppSettings reads the old dconf settings once (MGConfItem)
PKGCONFIG += mlite5

# The version lives only in the spec (Version:). qmake runs in the build
# engine, so it can read the spec from the source tree (shown on the About page).
APP_VERSION = $$system("grep -m1 '^Version:' $$_PRO_FILE_PWD_/rpm/harbour-klangfaenger.spec | tr -s ' ' | cut -d' ' -f2 | tr -cd '[:alnum:].'")
isEmpty(APP_VERSION): error("Could not read Version: from rpm/harbour-klangfaenger.spec")
DEFINES += APP_VERSION=\\\"$$APP_VERSION\\\"
QT += quick network dbus

QMAKE_LFLAGS += -rdynamic

SOURCES += src/harbour-klangfaenger.cpp \
    src/appsettings.cpp \
    src/backend.cpp \
    src/denoinstaller.cpp \
    src/sharereceiver.cpp \
    src/filejobs.cpp \
    src/fileops.cpp

HEADERS += src/backend.h \
    src/appsettings.h \
    src/denoinstaller.h \
    src/sharereceiver.h \
    src/filejobs.h \
    src/fileops.h \
    src/translation.h

DISTFILES += qml/harbour-klangfaenger.qml \
    qml/cover/CoverPage.qml \
    qml/pages/*.qml \
    qml/components/*.qml \
    backend/klangfaenger.py \
    rpm/harbour-klangfaenger.spec \
    harbour-klangfaenger.desktop \
    io.github.trullof.harbour-klangfaenger.service \
    translations/*.ts

# The texts in the code are German; -de stays untranslated, -en is the
# translation for every other language (src/translation.h).
TRANSLATIONS += translations/harbour-klangfaenger-de.ts \
    translations/harbour-klangfaenger-en.ts

SAILFISHAPP_ICONS = 86x86 108x108 128x128 172x172
