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
#ifndef SCROLLBACKHELPER_H
#define SCROLLBACKHELPER_H

#include <QObject>
#include <QByteArray>
#include <QString>

class ScrollbackHelper : public QObject {
    Q_OBJECT
public:
    explicit ScrollbackHelper(QObject *parent = nullptr);

    Q_INVOKABLE bool saveEncrypted(const QString &path, const QByteArray &data);
    Q_INVOKABLE QByteArray loadDecrypted(const QString &path);
    Q_INVOKABLE bool removeFile(const QString &path);
    Q_INVOKABLE bool fileExists(const QString &path);
    Q_INVOKABLE QString scrollbackDir();
};

#endif // SCROLLBACKHELPER_H
