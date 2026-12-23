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
#ifndef SCROLLBACKCRYPTO_H
#define SCROLLBACKCRYPTO_H

#include <QByteArray>
#include <QString>

class ScrollbackCrypto {
public:
    static bool saveEncrypted(const QString &path, const QByteArray &data);
    static QByteArray loadDecrypted(const QString &path);
    static bool removeFile(const QString &path);
    static QString scrollbackDir();
    static void cleanupStaleFiles(int maxAgeDays = 7);

private:
    static QByteArray getOrCreateKey();
    static qint32 keychainAdd(const QByteArray &key);
    static QByteArray keychainLoad(qint32 *status);
};

#endif // SCROLLBACKCRYPTO_H
