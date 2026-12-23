// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// ScrollbackCrypto (app/scrollbackcrypto.cpp) against a stand-in for the
// Keychain: the four SecItem calls and the names it passes them are defined
// here, and this program is linked without the Security framework, so the
// Keychain itself cannot be reached (test-scrollback-key.sh checks the
// program for that before it runs). Its scrollback folder is under HOME,
// which must be the test's own folder.
//
// One case a run, the key read once a run: scrollback-key <case>.
#include "scrollbackcrypto.h"

#include <Security/Security.h>

#include <QDir>
#include <QFile>
#include <QFileInfo>

#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <pwd.h>
#include <unistd.h>

// -------------------------------------------------------------------
// The stand-in
// -------------------------------------------------------------------

extern "C" {
const CFStringRef kSecClass = CFSTR("class");
const CFStringRef kSecClassGenericPassword = CFSTR("genp");
const CFStringRef kSecAttrService = CFSTR("svce");
const CFStringRef kSecAttrAccount = CFSTR("acct");
const CFStringRef kSecValueData = CFSTR("v_Data");
const CFStringRef kSecAttrAccessible = CFSTR("pdmn");
const CFStringRef kSecAttrAccessibleAfterFirstUnlock = CFSTR("ck");
const CFStringRef kSecReturnData = CFSTR("r_Data");
const CFStringRef kSecMatchLimit = CFSTR("m_Limit");
const CFStringRef kSecMatchLimitOne = CFSTR("m_LimitOne");
}

namespace {
struct Keychain {
    bool has = false;              // the item is there
    QByteArray key;                // what it holds
    OSStatus readFails = 0;        // what reading it answers, if not 0
    QByteArray addedMeanwhile;     // put there by another copy of the app between a read and an add
    int reads = 0, adds = 0, updates = 0, deletes = 0;
};
Keychain g;

QByteArray bytesOf(CFDictionaryRef dict)
{
    auto data = static_cast<CFDataRef>(CFDictionaryGetValue(dict, kSecValueData));
    return data ? QByteArray(reinterpret_cast<const char *>(CFDataGetBytePtr(data)), int(CFDataGetLength(data)))
                : QByteArray();
}
}

extern "C" {
OSStatus SecItemCopyMatching(CFDictionaryRef, CFTypeRef *result)
{
    g.reads++;
    if (g.readFails)
        return g.readFails;
    if (!g.has)
        return errSecItemNotFound;
    *result = CFDataCreate(nullptr, reinterpret_cast<const UInt8 *>(g.key.constData()), g.key.size());
    return errSecSuccess;
}

OSStatus SecItemAdd(CFDictionaryRef attributes, CFTypeRef *)
{
    g.adds++;
    if (!g.addedMeanwhile.isEmpty()) {
        g.has = true;
        g.key = g.addedMeanwhile;
        g.addedMeanwhile.clear();
    }
    if (g.has)
        return errSecDuplicateItem;
    g.has = true;
    g.key = bytesOf(attributes);
    return errSecSuccess;
}

OSStatus SecItemUpdate(CFDictionaryRef, CFDictionaryRef attributes)
{
    g.updates++;
    if (!g.has)
        return errSecItemNotFound;
    g.key = bytesOf(attributes);
    return errSecSuccess;
}

OSStatus SecItemDelete(CFDictionaryRef)
{
    g.deletes++;
    g.has = false;
    return errSecSuccess;
}
}

// -------------------------------------------------------------------
// The cases
// -------------------------------------------------------------------

namespace {
int failures = 0;

void check(bool ok, const char *what)
{
    if (!ok)
        failures++;
    std::printf("%s  %s\n", ok ? "ok  " : "FAIL", what);
}

QByteArray filled(char c) { return QByteArray(32, c); }

QByteArray readAll(const QString &path)
{
    QFile f(path);
    return f.open(QIODevice::ReadOnly) ? f.readAll() : QByteArray();
}

void write(const QString &path, const QByteArray &bytes)
{
    QFile f(path);
    if (!f.open(QIODevice::WriteOnly) || f.write(bytes) != bytes.size())
        std::abort();
}

// The key there and readable: what is saved loads, and the Keychain is only
// read.
void found(const QString &dir)
{
    g.has = true;
    g.key = filled('a');
    const QString path = dir + "/found.enc";
    check(ScrollbackCrypto::saveEncrypted(path, "rows"), "found: saved");
    check(ScrollbackCrypto::loadDecrypted(path) == "rows", "found: loaded");
    check(g.adds == 0 && g.updates == 0 && g.deletes == 0, "found: nothing written to the Keychain");
}

// The key there but not read (refused, locked, an empty item): it is still
// the key of every saved file. Nothing is written to the Keychain, saves
// leave the files there as they are, loads fail, and the Keychain is not
// asked again this run.
void unread(const QString &dir, const char *name)
{
    g.has = true;
    g.key = filled('a');
    const QString path = dir + "/kept.enc";
    write(path, "a file saved before");
    const bool saved = ScrollbackCrypto::saveEncrypted(path, "rows");
    const bool savedAgain = ScrollbackCrypto::saveEncrypted(dir + "/new.enc", "rows");
    const QByteArray loaded = ScrollbackCrypto::loadDecrypted(path);
    std::printf("      (%s: %d reads, %d adds, %d updates)\n", name, g.reads, g.adds, g.updates);
    check(!saved && !savedAgain, "unread key: saves skipped");
    check(readAll(path) == "a file saved before", "unread key: the file saved before as it was");
    check(!QFileInfo::exists(dir + "/new.enc") && !QFileInfo::exists(path + ".tmp"), "unread key: no file written");
    check(loaded.isEmpty(), "unread key: the load fails");
    check(g.adds == 0 && g.updates == 0 && g.deletes == 0, "unread key: nothing written to the Keychain");
    check(g.has && g.key == filled('a'), "unread key: the key there untouched");
    check(g.reads == 1, "unread key: the Keychain read once this run");
}

// No key there: one is made, added, never written over another.
void notFound(const QString &dir)
{
    const QString path = dir + "/new.enc";
    check(ScrollbackCrypto::saveEncrypted(path, "rows"), "not found: saved");
    check(g.adds == 1 && g.updates == 0, "not found: a new key added, none updated");
    check(g.has && g.key.size() == 32, "not found: the new key there");
    check(ScrollbackCrypto::loadDecrypted(path) == "rows", "not found: loaded with it");
}

// No key at the read, one there at the add (another copy of the app made
// it in between): that one is the key, kept as it is.
void race(const QString &dir)
{
    g.addedMeanwhile = filled('b');
    const QString path = dir + "/race.enc";
    check(ScrollbackCrypto::saveEncrypted(path, "rows"), "made meanwhile: saved");
    check(g.updates == 0 && g.key == filled('b'), "made meanwhile: that key kept, not written over");
    check(ScrollbackCrypto::loadDecrypted(path) == "rows", "made meanwhile: loaded");
}

// A file saved with another key: not loaded, and left where it is.
void wrongKey(const QString &dir)
{
    g.has = true;
    g.key = filled('a');
    const QString path = dir + "/other.enc";
    check(ScrollbackCrypto::saveEncrypted(path, "rows"), "another key: saved");
    const QByteArray before = readAll(path);
    g.key = filled('c');
    check(ScrollbackCrypto::loadDecrypted(path).isEmpty(), "another key: the load fails");
    check(readAll(path) == before, "another key: the file as it was");
    check(g.adds == 0 && g.updates == 0, "another key: nothing written to the Keychain");
}
}

int main(int argc, char **argv)
{
    // The scrollback folder is HOME's: never the person's.
    const QString home = QDir::homePath();
    const QByteArray own = qgetenv("SCROLLBACK_KEY_DIR");
    const passwd *pw = getpwuid(getuid());
    if (own.isEmpty() || !home.startsWith(QString::fromUtf8(own) + "/")
            || (pw && QDir(home) == QDir(QString::fromUtf8(pw->pw_dir)))) {
        std::fprintf(stderr, "HOME must be the test's own folder\n");
        return 2;
    }
    const QString dir = ScrollbackCrypto::scrollbackDir();
    if (!dir.startsWith(home + "/")) {
        std::fprintf(stderr, "the scrollback folder is not under HOME: %s\n", qPrintable(dir));
        return 2;
    }

    const char *name = argc > 1 ? argv[1] : "";
    if (!std::strcmp(name, "found")) {
        found(dir);
    } else if (!std::strcmp(name, "refused")) {
        g.readFails = errSecAuthFailed;
        unread(dir, name);
    } else if (!std::strcmp(name, "locked")) {
        g.readFails = errSecInteractionNotAllowed;
        unread(dir, name);
    } else if (!std::strcmp(name, "canceled")) {
        g.readFails = errSecUserCanceled;
        unread(dir, name);
    } else if (!std::strcmp(name, "empty")) {
        // Read, but holding nothing.
        g.has = true;
        g.key.clear();
        const QString path = dir + "/kept.enc";
        write(path, "a file saved before");
        const bool saved = ScrollbackCrypto::saveEncrypted(path, "rows");
        check(!saved && readAll(path) == "a file saved before", "empty item: the save skipped, the file as it was");
        check(g.adds == 0 && g.updates == 0 && g.deletes == 0, "empty item: nothing written to the Keychain");
    } else if (!std::strcmp(name, "notfound")) {
        notFound(dir);
    } else if (!std::strcmp(name, "race")) {
        race(dir);
    } else if (!std::strcmp(name, "wrongkey")) {
        wrongKey(dir);
    } else {
        std::fprintf(stderr, "no such case: %s\n", name);
        return 2;
    }
    return failures ? 1 : 0;
}
