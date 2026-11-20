TEMPLATE = app
TARGET = tst_framecolor
CONFIG += console c++17
CONFIG -= qt app_bundle

INCLUDEPATH += $$PWD/../../moonlight-common-c/moonlight-common-c/src
win32 {
    contains(QT_ARCH, x86_64): INCLUDEPATH += $$PWD/../../libs/windows/include/x64
    contains(QT_ARCH, arm64): INCLUDEPATH += $$PWD/../../libs/windows/include/ARM64
    contains(QT_ARCH, i386): INCLUDEPATH += $$PWD/../../libs/windows/include/x86
} else:macx:!disable-prebuilts {
    INCLUDEPATH += $$PWD/../../libs/mac/include
} else:unix {
    CONFIG += link_pkgconfig
    PKGCONFIG += libavutil
}

SOURCES += tst_framecolor.cpp
HEADERS += $$PWD/../../app/streaming/video/framecolor.h
