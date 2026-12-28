QT += qml quick widgets sql quickcontrols2 network
TARGET = crt-plus
# Xcode 26.4+ SDK: Qt headers call __yield() without including <arm_acle.h>
QMAKE_CXXFLAGS += -Wno-error=implicit-function-declaration
APP_VERSION = $$system(git -C \"$$PWD/..\" describe --tags --abbrev=0 2>/dev/null | sed -e \'s/^v//\')
isEmpty(APP_VERSION): APP_VERSION = "1.0.0"
APP_BUILD = $$system(git -C \"$$PWD/..\" rev-list --count HEAD 2>/dev/null)
isEmpty(APP_BUILD): APP_BUILD = "0"
DEFINES += APP_VERSION=\\\"$$APP_VERSION\\\" APP_BUILD=\\\"$$APP_BUILD\\\"

DESTDIR = $$OUT_PWD/../

INCLUDEPATH += $$PWD/../qmltermwidget/lib
INCLUDEPATH += $$PWD/../shared
LIBS += -L$$OUT_PWD/../qmltermwidget/QMLTermWidget -lqmltermwidget

HEADERS += \
    fileio.h \
    gitbranch.h \
    gitdirty.h \
    fontmanager.h \
    fontlistmodel.h \
    daemonlauncher.h \
    sessionmanagerbackend.h \
    remoteaccessbackend.h \
    scrollbackcrypto.h \
    scrollbackhelper.h \
    aisessionlookup.h \
    aiuses.h \
    crtplusnotes.h

SOURCES += main.cpp \
    fileio.cpp \
    gitbranch.cpp \
    gitdirty.cpp \
    fontmanager.cpp \
    fontlistmodel.cpp \
    daemonlauncher.cpp \
    sessionmanagerbackend.cpp \
    remoteaccessbackend.cpp \
    scrollbackcrypto.cpp \
    scrollbackhelper.cpp \
    hangwatchdog.cpp \
    aisessionlookup.cpp \
    aiuses.cpp \
    crtplusnotes.cpp

HEADERS += macutils.h macapps.h badgehelper.h sfsymbolprovider.h nativealert.h windowchrome.h hangwatchdog.h nativewebview.h dashboardview.h drophelper.h touchscreenitem.h simulatorview.h simulatorturn.h sharehelper.h optiongrip.h
OBJECTIVE_SOURCES += macutils.mm macapps.mm sfsymbolprovider.mm nativealert.mm windowchrome.mm nativewebview.mm dashboardview.mm drophelper.mm touchscreenitem.mm simulatorview.mm sharehelper.mm optiongrip.mm
LIBS += -framework AppKit -framework Security -framework WebKit -framework IOSurface -framework Metal -framework IOKit

# The app's text fields given each press with the time the Mac gave it
# (keepTextClickTimes).
HEADERS += clicktimes.h
SOURCES += clicktimes.cpp

# The pointer over a Chat View drawn curved, as its profile's screen is.
HEADERS += curvedpointer.h
SOURCES += curvedpointer.cpp

# How a file an AI tool saves is written, which crtplus shares.
HEADERS += ../shared/file_save.h
SOURCES += ../shared/file_save.cpp

# File panes: a file shown in a pane, text in AppKit's own editor, PDFs in
# PDFKit, pictures in ImageIO and AppKit, anything else in Quick Look; the
# folder it is in beside it (fileexplorer.mm).
HEADERS += filepaneview.h fileexplorer.h
OBJECTIVE_SOURCES += filepaneview.mm fileexplorer.mm
LIBS += -framework PDFKit -framework Quartz -framework UniformTypeIdentifiers -framework CoreText -framework ImageIO -framework CoreServices -framework QuartzCore

# Android emulator panes: the emulator's gRPC API (EmulatorController), through
# Qt's own GRPC and Protobuf modules. The sources Qt's generators made from the
# trimmed proto are kept in the tree (androidgrpc/regenerate.sh makes them
# again). Their headers are listed for moc, whose output qmake compiles: the
# .qpb.cpp files do not include it (see regenerate.sh).
QT += grpc protobuf
HEADERS += androidemulator.h androidemulatorview.h \
    androidgrpc/generated/emulator_controller.qpb.h \
    androidgrpc/generated/emulator_controller_client.grpc.qpb.h
SOURCES += androidemulator.cpp \
    androidgrpc/generated/emulator_controller.qpb.cpp \
    androidgrpc/generated/emulator_controller_client.grpc.qpb.cpp \
    androidgrpc/generated/emulator_controller_qtprotoreg.cpp
OBJECTIVE_SOURCES += androidemulatorview.mm

# An Android pane's audio input: one of the Mac's audio inputs, played into the
# device's microphone by a helper run on it over adb (AndroidMicFeed), for the
# AVDs given one (AndroidMicrophones). The helper's jar is kept in the tree as
# built (androidmic/rebuild.sh makes it again from CrtMic.java) and embedded:
# it is sent to the device each time the helper is started.
HEADERS += androidmicfeed.h androidmicrophones.h
SOURCES += androidmicfeed.cpp
OBJECTIVE_SOURCES += androidmicrophones.mm
RESOURCES += androidmic/androidmic.qrc
LIBS += -framework AudioToolbox -framework CoreAudio -framework AVFoundation

# What AI tools set on a simulator or Android pane's device beyond its
# screen: settings, host priority, boot options, apps, load (simctl, adb).
HEADERS += devicecontrol.h
SOURCES += devicecontrol.cpp

# Dictation and reading aloud (SpeechService, the `speech` of QML): Speech's
# recognizer on AVAudioEngine's input, AVSpeechSynthesizer, and NaturalLanguage
# for the language a reply is in, to say it in a voice of that language;
# Accessibility to open System Settings where Personal Voice is allowed.
HEADERS += speechservice.h
SOURCES += speechservice.cpp
OBJECTIVE_SOURCES += applespeech.mm
LIBS += -framework Speech -framework NaturalLanguage -framework Accessibility

# Chat View's printing sound, made here (PrintingSound, `printingSound` of QML).
HEADERS += printingsound.h
OBJECTIVE_SOURCES += printingsound.mm

# A code block's keywords, strings and comments in a Chat View's card, in
# tones of its text's color (CodeHighlighter, RepliesView's CodePart).
HEADERS += codehighlighter.h
SOURCES += codehighlighter.cpp

# Mermaid diagrams in a Chat View's card (MermaidRenderer, `diagrams` in
# QML): drawn by mermaid.js in one offscreen WKWebView for the whole app and
# shown as pictures. mermaid 13.0.0, MIT; its license and notices beside it.
HEADERS += mermaidrenderer.h
OBJECTIVE_SOURCES += mermaidrenderer.mm
RESOURCES += mermaid/mermaid.qrc

# Swift: the system translation popover. swiftc compiles each file to one
# object for the app's architecture, SDK and minimum macOS, linked with the rest.
HEADERS += translationpopover.h
SOURCES += translationpopover.cpp
SWIFT_SOURCES = translationpopover.swift
SWIFT_ARCH = $$QMAKE_APPLE_DEVICE_ARCHS
isEmpty(SWIFT_ARCH): SWIFT_ARCH = $$QT_ARCHS
!count(SWIFT_ARCH, 1): error("The Swift step builds one architecture, not: $$SWIFT_ARCH")
swift.input = SWIFT_SOURCES
swift.output = ${QMAKE_FILE_BASE}_swift.o
swift.commands = /usr/bin/xcrun --sdk $$QMAKE_MAC_SDK swiftc -parse-as-library -swift-version 6 -O \
    -target $${SWIFT_ARCH}-apple-macos$${QMAKE_MACOSX_DEPLOYMENT_TARGET} \
    -sdk $$shell_quote($$QMAKE_MAC_SDK_PATH) -module-name ${QMAKE_FILE_BASE} \
    -emit-object ${QMAKE_FILE_IN} -o ${QMAKE_FILE_OUT}
swift.variable_out = OBJECTS
swift.name = swiftc ${QMAKE_FILE_IN}
QMAKE_EXTRA_COMPILERS += swift
# The object names the Swift libraries it needs; they are found where swiftc's
# own link looks (the SDK, and the toolchain for back-deployment shims) and
# load from /usr/lib/swift. Translation exists from macOS 14.4 only, so it is
# linked weak: on 14.0-14.3 the app starts, and the popover reports unavailable.
SWIFTC_PATH = $$system(/usr/bin/xcrun --sdk $$QMAKE_MAC_SDK --find swiftc)
SWIFT_TOOLCHAIN_LIB = $$dirname(SWIFTC_PATH)/../lib/swift/macosx
LIBS += -L$$shell_quote($$QMAKE_MAC_SDK_PATH/usr/lib/swift) -L$$shell_quote($$SWIFT_TOOLCHAIN_LIB)
LIBS += -weak_framework Translation -weak_framework _Translation_SwiftUI
QMAKE_RPATHDIR += /usr/lib/swift
PLIST = $$DESTDIR/crt-plus.app/Contents/Info.plist
# Sparkle update framework (optional — only if third_party/Sparkle is present)
SPARKLE_DIR = $$PWD/../third_party/Sparkle
exists($$SPARKLE_DIR/Sparkle.framework) {
    DEFINES += HAVE_SPARKLE
    HEADERS += sparkleupdater.h
    QMAKE_OBJECTIVE_CFLAGS += -F\"$$SPARKLE_DIR\"
    QMAKE_LFLAGS += -F\"$$SPARKLE_DIR\"
    LIBS += -framework Sparkle
    QMAKE_RPATHDIR += @executable_path/../Frameworks
    # Copy Sparkle.framework into app bundle
    QMAKE_POST_LINK += mkdir -p \"$$DESTDIR/crt-plus.app/Contents/Frameworks\" && cp -a \"$$SPARKLE_DIR/Sparkle.framework\" \"$$DESTDIR/crt-plus.app/Contents/Frameworks/\" ;
    # Sparkle plist entries (feed URL and public signing key)
    QMAKE_POST_LINK += /usr/libexec/PlistBuddy -c \"Set :SUFeedURL 'https://crtplus.fromhelloworld.com/update/appcast.xml'\" \"$$PLIST\" 2>/dev/null || /usr/libexec/PlistBuddy -c \"Add :SUFeedURL string 'https://crtplus.fromhelloworld.com/update/appcast.xml'\" \"$$PLIST\" ;
    QMAKE_POST_LINK += /usr/libexec/PlistBuddy -c \"Set :SUPublicEDKey '/13lX64sKZsLSMeR5loxKflg9pWzFV7ymsxEEkvaOaA='\" \"$$PLIST\" 2>/dev/null || /usr/libexec/PlistBuddy -c \"Add :SUPublicEDKey string '/13lX64sKZsLSMeR5loxKflg9pWzFV7ymsxEEkvaOaA='\" \"$$PLIST\" ;
}
# Companion app banner (optional — only if companion_app.pri is present)
exists($$PWD/companion_app.pri) {
    include($$PWD/companion_app.pri)
    DEFINES += HAVE_COMPANION_APP
    # Generate header (spaces in values break DEFINES; write a header instead)
    COMPANION_HDR = $$OUT_PWD/companion_app_config.h
    COMPANION_HDR_CONTENT = \
        "$${LITERAL_HASH}pragma once" \
        "$${LITERAL_HASH}define COMPANION_APP_NAME \"$$COMPANION_APP_NAME\"" \
        "$${LITERAL_HASH}define COMPANION_APP_DESC \"$$COMPANION_APP_DESC\"" \
        "$${LITERAL_HASH}define COMPANION_APP_URL \"$$COMPANION_APP_URL\"" \
        "$${LITERAL_HASH}define COMPANION_APP_CAPTION \"$$COMPANION_APP_CAPTION\""
    write_file($$COMPANION_HDR, COMPANION_HDR_CONTENT)
    INCLUDEPATH += $$OUT_PWD
}
# Set display name to "CRT Plus" (Finder shows this instead of the binary name)
QMAKE_POST_LINK += /usr/libexec/PlistBuddy -c \"Set :CFBundleDisplayName 'CRT Plus'\" \"$$DESTDIR/crt-plus.app/Contents/Info.plist\" 2>/dev/null || /usr/libexec/PlistBuddy -c \"Add :CFBundleDisplayName string 'CRT Plus'\" \"$$DESTDIR/crt-plus.app/Contents/Info.plist\" ;
QMAKE_POST_LINK += /usr/libexec/PlistBuddy -c \"Set :CFBundleName 'CRT Plus'\" \"$$DESTDIR/crt-plus.app/Contents/Info.plist\" 2>/dev/null || /usr/libexec/PlistBuddy -c \"Add :CFBundleName string 'CRT Plus'\" \"$$DESTDIR/crt-plus.app/Contents/Info.plist\" ;
# Start as LSUIElement (no dock icon). Primary instance promotes itself to Regular.
QMAKE_POST_LINK += /usr/libexec/PlistBuddy -c \"Add :LSUIElement bool true\" \"$$DESTDIR/crt-plus.app/Contents/Info.plist\" 2>/dev/null || /usr/libexec/PlistBuddy -c \"Set :LSUIElement true\" \"$$DESTDIR/crt-plus.app/Contents/Info.plist\" ;
# Put the terminal plugin in the bundle, and point the app at that copy, so the
# app built by a plain `qmake6 && make` starts. The app links the plugin's dylib
# itself, and must load the SAME file the QML engine loads from PlugIns/, or the
# C++ types are registered twice. install_name_tool signs the executable again
# itself, as the linker did.
QMAKE_POST_LINK += rm -rf \"$$DESTDIR/crt-plus.app/Contents/PlugIns/QMLTermWidget\" && mkdir -p \"$$DESTDIR/crt-plus.app/Contents/PlugIns\" && cp -R \"$$OUT_PWD/../qmltermwidget/QMLTermWidget\" \"$$DESTDIR/crt-plus.app/Contents/PlugIns/\" ;
QMAKE_POST_LINK += install_name_tool -change libqmltermwidget.dylib @executable_path/../PlugIns/QMLTermWidget/libqmltermwidget.dylib \"$$DESTDIR/crt-plus.app/Contents/MacOS/crt-plus\" ;
# The documents the app opens (DocumentTypes.plist): folders, dropped on the
# Dock icon, in a new window at them, and the files a file pane shows, in
# Finder's Open With; and the languages macOS has no type for. Merge adds
# only keys the plist lacks, so both are deleted first.
QMAKE_POST_LINK += /usr/libexec/PlistBuddy -c \"Delete :CFBundleDocumentTypes\" \"$$PLIST\" 2>/dev/null ; /usr/libexec/PlistBuddy -c \"Delete :UTImportedTypeDeclarations\" \"$$PLIST\" 2>/dev/null ; /usr/libexec/PlistBuddy -c \"Merge \\\"$$PWD/DocumentTypes.plist\\\"\" \"$$PLIST\" ;
# Register as Finder Services provider (right-click folder menu)
QMAKE_POST_LINK += /usr/libexec/PlistBuddy -c \"Delete :NSServices\" \"$$PLIST\" 2>/dev/null ; \
    /usr/libexec/PlistBuddy -c \"Add :NSServices array\" \"$$PLIST\" && \
    /usr/libexec/PlistBuddy -c \"Add :NSServices:0 dict\" \"$$PLIST\" && \
    /usr/libexec/PlistBuddy -c \"Add :NSServices:0:NSMessage string openFolderInTerminal\" \"$$PLIST\" && \
    /usr/libexec/PlistBuddy -c \"Add :NSServices:0:NSPortName string crt-plus\" \"$$PLIST\" && \
    /usr/libexec/PlistBuddy -c \"Add :NSServices:0:NSMenuItem dict\" \"$$PLIST\" && \
    /usr/libexec/PlistBuddy -c \"Add :NSServices:0:NSMenuItem:default string 'New CRT Plus at Folder'\" \"$$PLIST\" && \
    /usr/libexec/PlistBuddy -c \"Add :NSServices:0:NSSendFileTypes array\" \"$$PLIST\" && \
    /usr/libexec/PlistBuddy -c \"Add :NSServices:0:NSSendFileTypes:0 string public.folder\" \"$$PLIST\" && \
    /usr/libexec/PlistBuddy -c \"Add :NSServices:0:NSRequiredContext dict\" \"$$PLIST\" && \
    /usr/libexec/PlistBuddy -c \"Add :NSServices:1 dict\" \"$$PLIST\" && \
    /usr/libexec/PlistBuddy -c \"Add :NSServices:1:NSMessage string openFolderInTab\" \"$$PLIST\" && \
    /usr/libexec/PlistBuddy -c \"Add :NSServices:1:NSPortName string crt-plus\" \"$$PLIST\" && \
    /usr/libexec/PlistBuddy -c \"Add :NSServices:1:NSMenuItem dict\" \"$$PLIST\" && \
    /usr/libexec/PlistBuddy -c \"Add :NSServices:1:NSMenuItem:default string 'New CRT Plus Tab at Folder'\" \"$$PLIST\" && \
    /usr/libexec/PlistBuddy -c \"Add :NSServices:1:NSSendFileTypes array\" \"$$PLIST\" && \
    /usr/libexec/PlistBuddy -c \"Add :NSServices:1:NSSendFileTypes:0 string public.folder\" \"$$PLIST\" && \
    /usr/libexec/PlistBuddy -c \"Add :NSServices:1:NSRequiredContext dict\" \"$$PLIST\" ;
# Microphone usage description: dictation into a prompt box (SpeechService), and
# the command-line tools run in a tab, which ask under the app's name.
QMAKE_POST_LINK += /usr/libexec/PlistBuddy -c \"Set :NSMicrophoneUsageDescription 'CRT Plus uses the microphone when you dictate a prompt, and lets command-line tools running in it (such as voice-enabled assistants) use it.'\" \"$$PLIST\" 2>/dev/null || /usr/libexec/PlistBuddy -c \"Add :NSMicrophoneUsageDescription string 'CRT Plus uses the microphone when you dictate a prompt, and lets command-line tools running in it (such as voice-enabled assistants) use it.'\" \"$$PLIST\" ;
# Speech recognition usage description: without it, asking for speech
# recognition ends the app.
QMAKE_POST_LINK += /usr/libexec/PlistBuddy -c \"Set :NSSpeechRecognitionUsageDescription 'CRT Plus turns what you dictate into text. It does so on this Mac, and sends your voice to Apple only for a language this Mac cannot recognize, when you allow it.'\" \"$$PLIST\" 2>/dev/null || /usr/libexec/PlistBuddy -c \"Add :NSSpeechRecognitionUsageDescription string 'CRT Plus turns what you dictate into text. It does so on this Mac, and sends your voice to Apple only for a language this Mac cannot recognize, when you allow it.'\" \"$$PLIST\" ;
# Version keys
QMAKE_POST_LINK += /usr/libexec/PlistBuddy -c \"Set :CFBundleShortVersionString '$$APP_VERSION'\" \"$$PLIST\" 2>/dev/null || /usr/libexec/PlistBuddy -c \"Add :CFBundleShortVersionString string '$$APP_VERSION'\" \"$$PLIST\" ;
QMAKE_POST_LINK += /usr/libexec/PlistBuddy -c \"Set :CFBundleVersion '$$APP_BUILD'\" \"$$PLIST\" 2>/dev/null || /usr/libexec/PlistBuddy -c \"Add :CFBundleVersion string '$$APP_BUILD'\" \"$$PLIST\" ;
ICON = icons/crt-plus.icns

RESOURCES += qml/resources.qrc

# Shader compilation (Qt Shader Baker)
QSB_BIN = $$[QT_HOST_BINS]/qsb
isEmpty(QSB_BIN): QSB_BIN = $$[QT_INSTALL_BINS]/qsb

SHADERS_DIR = $${_PRO_FILE_PWD_}/shaders
SHADERS += $$files($$SHADERS_DIR/*.frag) $$files($$SHADERS_DIR/*.vert)
SHADERS -= $$SHADERS_DIR/terminal_dynamic.frag
SHADERS -= $$SHADERS_DIR/terminal_static.frag
SHADERS -= $$SHADERS_DIR/passthrough.vert

qsb.input = SHADERS
qsb.output = ../../app/shaders/${QMAKE_FILE_NAME}.qsb
qsb.commands = $$QSB_BIN --glsl \"100 es,120,150\" --hlsl 50 --msl 12 --qt6 -o ${QMAKE_FILE_OUT} ${QMAKE_FILE_IN}
qsb.clean = $$qsb.output
qsb.name = qsb ${QMAKE_FILE_IN}
qsb.variable_out = QSB_FILES
QMAKE_EXTRA_COMPILERS += qsb
PRE_TARGETDEPS += $$QSB_FILES
OTHER_FILES += $$SHADERS $$QSB_FILES

DYNAMIC_SHADER = $$SHADERS_DIR/terminal_dynamic.frag
STATIC_SHADER = $$SHADERS_DIR/terminal_static.frag

RASTER_MODES = 0 1 2 3 4
BINARY_FLAGS = 0 1
VARIANT_SHADER_DIR = $$relative_path($$PWD/shaders, $$OUT_PWD)
VARIANT_OUTPUTS =

for(raster_mode, RASTER_MODES) {
    for(burn_in, BINARY_FLAGS) {
        for(display_frame, BINARY_FLAGS) {
            for(chroma_on, BINARY_FLAGS) {
                dynamic_variant = terminal_dynamic_raster$${raster_mode}_burn$${burn_in}_frame$${display_frame}_chroma$${chroma_on}
                dynamic_output = $${VARIANT_SHADER_DIR}/$${dynamic_variant}.frag.qsb
                dynamic_target = shader_variant_$${dynamic_variant}
                $${dynamic_target}.target = $${dynamic_output}
                $${dynamic_target}.depends = $$DYNAMIC_SHADER
                $${dynamic_target}.commands = $$QSB_BIN --glsl \"100 es,120,150\" --hlsl 50 --msl 12 --qt6 -DCRT_RASTER_MODE=$${raster_mode} -DCRT_BURN_IN=$${burn_in} -DCRT_DISPLAY_FRAME=$${display_frame} -DCRT_CHROMA=$${chroma_on} -o \"$${dynamic_output}\" \"$$DYNAMIC_SHADER\"
                QMAKE_EXTRA_TARGETS += $${dynamic_target}
                VARIANT_OUTPUTS += $${dynamic_output}
            }
        }
    }
}

for(rgb_shift, BINARY_FLAGS) {
    for(bloom_on, BINARY_FLAGS) {
        for(curve_on, BINARY_FLAGS) {
            for(shine_on, BINARY_FLAGS) {
                static_variant = terminal_static_rgb$${rgb_shift}_bloom$${bloom_on}_curve$${curve_on}_shine$${shine_on}
                static_output = $${VARIANT_SHADER_DIR}/$${static_variant}.frag.qsb
                static_target = shader_variant_$${static_variant}
                $${static_target}.target = $${static_output}
                $${static_target}.depends = $$STATIC_SHADER
                $${static_target}.commands = $$QSB_BIN --glsl \"100 es,120,150\" --hlsl 50 --msl 12 --qt6 -DCRT_RGB_SHIFT=$${rgb_shift} -DCRT_BLOOM=$${bloom_on} -DCRT_CURVATURE=$${curve_on} -DCRT_FRAME_SHININESS=$${shine_on} -o \"$${static_output}\" \"$$STATIC_SHADER\"
                QMAKE_EXTRA_TARGETS += $${static_target}
                VARIANT_OUTPUTS += $${static_output}
            }
        }
    }
}
PRE_TARGETDEPS += $${VARIANT_OUTPUTS}
