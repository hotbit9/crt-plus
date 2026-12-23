/*******************************************************************************
* Copyright (c) 2026 "Alex Fabri"
* https://crtplus.fromhelloworld.com
* https://github.com/hotbit9/crt-plus
*
* This file is part of CRT Plus.
*
* CRT Plus is free software: you can redistribute it and/or modify
* it under the terms of the GNU General Public License as published by
* the Free Software Foundation, either version 3 of the License, or
* (at your option) any later version.
*
* This program is distributed in the hope that it will be useful,
* but WITHOUT ANY WARRANTY; without even the implied warranty of
* MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
* GNU General Public License for more details.
*
* You should have received a copy of the GNU General Public License
* along with this program.  If not, see <http://www.gnu.org/licenses/>.
*******************************************************************************/
#include "scrollbackcrypto.h"

#include <CommonCrypto/CommonCryptor.h>
#include <CommonCrypto/CommonHMAC.h>
#include <CommonCrypto/CommonRandom.h>
#include <Security/Security.h>

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QDirIterator>
#include <QDateTime>
#include <QtDebug>
#include <cstring>

static constexpr int KEY_SIZE = 32;      // AES-256
static constexpr int IV_SIZE = 16;       // AES block size
static constexpr int HMAC_SIZE = 32;     // SHA-256

static const char *KEYCHAIN_SERVICE = "com.crt-plus.scrollback";
static const char *KEYCHAIN_ACCOUNT = "encryption-key";

// -------------------------------------------------------------------
// Constant-time comparison (prevents timing side-channels on HMAC)
// -------------------------------------------------------------------

static bool constantTimeEqual(const unsigned char *a, const unsigned char *b, size_t len)
{
    unsigned char diff = 0;
    for (size_t i = 0; i < len; i++)
        diff |= a[i] ^ b[i];
    return diff == 0;
}

// -------------------------------------------------------------------
// Securely zero a QByteArray (prevents optimizer from eliding the clear)
// -------------------------------------------------------------------

static void secureZeroByteArray(QByteArray &ba)
{
    if (!ba.isEmpty()) {
        memset_s(ba.data(), ba.size(), 0, ba.size());
        ba.clear();
    }
}

// -------------------------------------------------------------------
// Key derivation: HMAC-SHA256(master, label) -> 32-byte derived key
// -------------------------------------------------------------------

static QByteArray deriveKey(const QByteArray &master, const char *label)
{
    QByteArray derived(HMAC_SIZE, 0);
    CCHmac(kCCHmacAlgSHA256,
           master.constData(), master.size(),
           label, strlen(label),
           reinterpret_cast<unsigned char *>(derived.data()));
    return derived;
}

// -------------------------------------------------------------------
// macOS Keychain: add the encryption key, never over one already there
// -------------------------------------------------------------------

qint32 ScrollbackCrypto::keychainAdd(const QByteArray &key)
{
    CFStringRef service = CFStringCreateWithCString(nullptr, KEYCHAIN_SERVICE, kCFStringEncodingUTF8);
    CFStringRef account = CFStringCreateWithCString(nullptr, KEYCHAIN_ACCOUNT, kCFStringEncodingUTF8);
    CFDataRef keyData = CFDataCreate(nullptr,
                                     reinterpret_cast<const UInt8 *>(key.constData()),
                                     key.size());

    CFMutableDictionaryRef query = CFDictionaryCreateMutable(nullptr, 0,
        &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    CFDictionarySetValue(query, kSecClass, kSecClassGenericPassword);
    CFDictionarySetValue(query, kSecAttrService, service);
    CFDictionarySetValue(query, kSecAttrAccount, account);
    CFDictionarySetValue(query, kSecValueData, keyData);
    CFDictionarySetValue(query, kSecAttrAccessible, kSecAttrAccessibleAfterFirstUnlock);

    OSStatus status = SecItemAdd(query, nullptr);

    CFRelease(query);
    CFRelease(keyData);
    CFRelease(account);
    CFRelease(service);
    return status;
}

// -------------------------------------------------------------------
// macOS Keychain: load encryption key (empty with `status` not
// errSecSuccess, or errSecSuccess for an item holding nothing)
// -------------------------------------------------------------------

QByteArray ScrollbackCrypto::keychainLoad(qint32 *status)
{
    CFStringRef service = CFStringCreateWithCString(nullptr, KEYCHAIN_SERVICE, kCFStringEncodingUTF8);
    CFStringRef account = CFStringCreateWithCString(nullptr, KEYCHAIN_ACCOUNT, kCFStringEncodingUTF8);

    CFMutableDictionaryRef query = CFDictionaryCreateMutable(nullptr, 0,
        &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    CFDictionarySetValue(query, kSecClass, kSecClassGenericPassword);
    CFDictionarySetValue(query, kSecAttrService, service);
    CFDictionarySetValue(query, kSecAttrAccount, account);
    CFDictionarySetValue(query, kSecReturnData, kCFBooleanTrue);
    CFDictionarySetValue(query, kSecMatchLimit, kSecMatchLimitOne);

    CFTypeRef result = nullptr;
    *status = SecItemCopyMatching(query, &result);

    QByteArray key;
    if (*status == errSecSuccess && result) {
        CFDataRef data = static_cast<CFDataRef>(result);
        key = QByteArray(reinterpret_cast<const char *>(CFDataGetBytePtr(data)),
                         static_cast<int>(CFDataGetLength(data)));
        CFRelease(result);
    }

    CFRelease(query);
    CFRelease(account);
    CFRelease(service);
    return key;
}

// -------------------------------------------------------------------
// Get or create master encryption key
// -------------------------------------------------------------------

// Set once the Keychain holds a key that could not be read: none for the
// rest of the run (getOrCreateKey).
static bool s_noKey = false;

QByteArray ScrollbackCrypto::getOrCreateKey()
{
    if (s_noKey)
        return QByteArray();

    qint32 status = errSecSuccess;
    QByteArray key = keychainLoad(&status);
    if (!key.isEmpty())
        return key;

    // Only a key that is not there is made. One that could not be read
    // (access refused, the Keychain locked, an item holding nothing) is still
    // the key every saved file is encrypted with: a new one in its place
    // would leave them all unreadable. None this run then, without asking
    // again: loads fail and their files stay (PreprocessedTerminal), and
    // saves are skipped rather than written over good files.
    if (status != errSecItemNotFound) {
        s_noKey = true;
        qWarning() << "ScrollbackCrypto: the key could not be read, OSStatus:" << status
                   << "- saved history is neither restored nor saved until the app is launched again";
        return QByteArray();
    }

    // Generate a new random 256-bit key
    key.resize(KEY_SIZE);
    CCRNGStatus rngStatus = CCRandomGenerateBytes(key.data(), KEY_SIZE);
    if (rngStatus != kCCSuccess) {
        qWarning() << "ScrollbackCrypto: CCRandomGenerateBytes failed:" << rngStatus;
        return QByteArray();
    }

    const qint32 added = keychainAdd(key);
    if (added == errSecSuccess)
        return key;
    secureZeroByteArray(key);

    // Added meanwhile, by another copy of the app: that one is the key, the
    // files it saves already its.
    if (added == errSecDuplicateItem) {
        key = keychainLoad(&status);
        if (!key.isEmpty())
            return key;
    }
    s_noKey = true;
    qWarning() << "ScrollbackCrypto: no key could be added, OSStatus:" << added
               << "- saved history is neither restored nor saved until the app is launched again";
    return QByteArray();
}

// -------------------------------------------------------------------
// Encrypt and save to file (atomic write)
// -------------------------------------------------------------------

bool ScrollbackCrypto::saveEncrypted(const QString &path, const QByteArray &data)
{
    if (data.isEmpty())
        return false;

    QByteArray masterKey = getOrCreateKey();
    if (masterKey.isEmpty())
        return false;

    QByteArray encKey = deriveKey(masterKey, "encrypt");
    QByteArray macKey = deriveKey(masterKey, "mac");
    secureZeroByteArray(masterKey);

    // Generate random IV
    unsigned char iv[IV_SIZE];
    CCRNGStatus rngStatus = CCRandomGenerateBytes(iv, IV_SIZE);
    if (rngStatus != kCCSuccess) {
        qWarning() << "ScrollbackCrypto: failed to generate IV:" << rngStatus;
        secureZeroByteArray(encKey);
        secureZeroByteArray(macKey);
        return false;
    }

    // Encrypt: output buffer needs room for PKCS7 padding (up to one extra block)
    size_t ciphertextBufSize = static_cast<size_t>(data.size()) + kCCBlockSizeAES128;
    QByteArray ciphertext(static_cast<int>(ciphertextBufSize), 0);
    size_t ciphertextLen = 0;

    CCCryptorStatus cryptStatus = CCCrypt(
        kCCEncrypt,
        kCCAlgorithmAES,
        kCCOptionPKCS7Padding,
        encKey.constData(), KEY_SIZE,
        iv,
        data.constData(), data.size(),
        ciphertext.data(), ciphertextBufSize,
        &ciphertextLen);

    secureZeroByteArray(encKey);

    if (cryptStatus != kCCSuccess) {
        qWarning() << "ScrollbackCrypto: encryption failed:" << cryptStatus;
        secureZeroByteArray(macKey);
        return false;
    }
    ciphertext.truncate(static_cast<int>(ciphertextLen));

    // Compute HMAC-SHA256 over (IV || ciphertext)
    unsigned char hmac[HMAC_SIZE];
    CCHmacContext hmacCtx;
    CCHmacInit(&hmacCtx, kCCHmacAlgSHA256, macKey.constData(), macKey.size());
    CCHmacUpdate(&hmacCtx, iv, IV_SIZE);
    CCHmacUpdate(&hmacCtx, ciphertext.constData(), ciphertext.size());
    CCHmacFinal(&hmacCtx, hmac);
    secureZeroByteArray(macKey);
    memset_s(&hmacCtx, sizeof(hmacCtx), 0, sizeof(hmacCtx));

    // Atomic write: write to tmp, then rename
    QString tmpPath = path + QStringLiteral(".tmp");
    QFile tmpFile(tmpPath);
    if (!tmpFile.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
        qWarning() << "ScrollbackCrypto: cannot create temp file:" << tmpPath;
        return false;
    }

    // Set restrictive permissions immediately after open, before writing data.
    // This closes the window where the file is readable by other users.
    tmpFile.setPermissions(QFile::ReadOwner | QFile::WriteOwner);

    // File format: [16B IV][ciphertext][32B HMAC]
    bool writeOk = true;
    writeOk = writeOk && tmpFile.write(reinterpret_cast<const char *>(iv), IV_SIZE) == IV_SIZE;
    writeOk = writeOk && tmpFile.write(ciphertext) == ciphertext.size();
    writeOk = writeOk && tmpFile.write(reinterpret_cast<const char *>(hmac), HMAC_SIZE) == HMAC_SIZE;
    tmpFile.close();

    if (!writeOk) {
        qWarning() << "ScrollbackCrypto: write failed (disk full?):" << tmpPath;
        QFile::remove(tmpPath);
        return false;
    }

    // Atomic rename
    QFile::remove(path);
    if (!QFile::rename(tmpPath, path)) {
        qWarning() << "ScrollbackCrypto: rename failed:" << tmpPath << "->" << path;
        QFile::remove(tmpPath);
        return false;
    }

    return true;
}

// -------------------------------------------------------------------
// Load and decrypt from file
// -------------------------------------------------------------------

QByteArray ScrollbackCrypto::loadDecrypted(const QString &path)
{
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly)) {
        // Not an error — file may simply not exist (fresh install, discarded session)
        return QByteArray();
    }

    QByteArray fileData = file.readAll();
    file.close();

    // Minimum size: IV + at least 1 byte ciphertext + HMAC
    int minSize = IV_SIZE + 1 + HMAC_SIZE;
    if (fileData.size() < minSize) {
        qWarning() << "ScrollbackCrypto: file too small:" << path;
        return QByteArray();
    }

    QByteArray masterKey = getOrCreateKey();
    if (masterKey.isEmpty())
        return QByteArray();

    QByteArray encKey = deriveKey(masterKey, "encrypt");
    QByteArray macKey = deriveKey(masterKey, "mac");
    secureZeroByteArray(masterKey);

    // Extract components
    const unsigned char *ivPtr = reinterpret_cast<const unsigned char *>(fileData.constData());
    int ciphertextLen = fileData.size() - IV_SIZE - HMAC_SIZE;
    const unsigned char *ciphertextPtr = ivPtr + IV_SIZE;
    const unsigned char *storedHmac = ivPtr + IV_SIZE + ciphertextLen;

    // Verify HMAC first (Encrypt-then-MAC: verify before decrypting)
    unsigned char computedHmac[HMAC_SIZE];
    CCHmacContext hmacCtx;
    CCHmacInit(&hmacCtx, kCCHmacAlgSHA256, macKey.constData(), macKey.size());
    CCHmacUpdate(&hmacCtx, ivPtr, IV_SIZE);
    CCHmacUpdate(&hmacCtx, ciphertextPtr, ciphertextLen);
    CCHmacFinal(&hmacCtx, computedHmac);
    memset_s(&hmacCtx, sizeof(hmacCtx), 0, sizeof(hmacCtx));

    if (!constantTimeEqual(computedHmac, storedHmac, HMAC_SIZE)) {
        qWarning() << "ScrollbackCrypto: HMAC verification failed:" << path;
        secureZeroByteArray(encKey);
        secureZeroByteArray(macKey);
        memset_s(computedHmac, HMAC_SIZE, 0, HMAC_SIZE);
        return QByteArray();
    }
    secureZeroByteArray(macKey);
    memset_s(computedHmac, HMAC_SIZE, 0, HMAC_SIZE);

    // Decrypt
    size_t plaintextBufSize = static_cast<size_t>(ciphertextLen) + kCCBlockSizeAES128;
    QByteArray plaintext(static_cast<int>(plaintextBufSize), 0);
    size_t plaintextLen = 0;

    CCCryptorStatus cryptStatus = CCCrypt(
        kCCDecrypt,
        kCCAlgorithmAES,
        kCCOptionPKCS7Padding,
        encKey.constData(), KEY_SIZE,
        ivPtr,
        ciphertextPtr, ciphertextLen,
        plaintext.data(), plaintextBufSize,
        &plaintextLen);

    secureZeroByteArray(encKey);

    if (cryptStatus != kCCSuccess) {
        qWarning() << "ScrollbackCrypto: decryption failed:" << cryptStatus;
        secureZeroByteArray(plaintext);
        return QByteArray();
    }

    plaintext.truncate(static_cast<int>(plaintextLen));
    return plaintext;
}

// -------------------------------------------------------------------
// Remove a scrollback file
// -------------------------------------------------------------------

bool ScrollbackCrypto::removeFile(const QString &path)
{
    return QFile::remove(path);
}

// -------------------------------------------------------------------
// Scrollback directory (created on first access)
// -------------------------------------------------------------------

QString ScrollbackCrypto::scrollbackDir()
{
    QString home = QDir::homePath();
    QString dir = home + QStringLiteral("/Library/Application Support/CRT Plus/scrollback");

    // Only create and set permissions on first call (or if directory was deleted)
    QDir d(dir);
    if (!d.exists()) {
        QDir().mkpath(dir);
        // Set directory permissions to 0700 (owner only)
        QFile::setPermissions(dir,
            QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner);
    }

    return dir;
}

// -------------------------------------------------------------------
// Clean up stale .enc files older than maxAgeDays
// -------------------------------------------------------------------

void ScrollbackCrypto::cleanupStaleFiles(int maxAgeDays)
{
    QString dir = scrollbackDir();
    QDateTime cutoff = QDateTime::currentDateTime().addDays(-maxAgeDays);

    QDirIterator it(dir, QStringList() << QStringLiteral("*.enc"), QDir::Files);
    while (it.hasNext()) {
        it.next();
        QFileInfo info = it.fileInfo();
        if (info.lastModified() < cutoff)
            QFile::remove(info.absoluteFilePath());
    }
}
