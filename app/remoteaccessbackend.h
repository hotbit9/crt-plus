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
#ifndef REMOTEACCESSBACKEND_H
#define REMOTEACCESSBACKEND_H

#include <QObject>
#include <QSettings>
#include <QTimer>
#include <QVariantList>
#include <QVariantMap>

class RemoteAccessBackend : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool enabled READ enabled WRITE setEnabled NOTIFY enabledChanged)
    Q_PROPERTY(int tcpPort READ tcpPort WRITE setTcpPort NOTIFY tcpPortChanged)
    Q_PROPERTY(QString pairingCode READ pairingCode NOTIFY pairingCodeChanged)
    Q_PROPERTY(int pairingCodeSecondsLeft READ pairingCodeSecondsLeft NOTIFY pairingCodeSecondsLeftChanged)
    Q_PROPERTY(bool remoteActive READ remoteActive NOTIFY remoteActiveChanged)
    Q_PROPERTY(int remoteClientCount READ remoteClientCount NOTIFY remoteClientCountChanged)
    Q_PROPERTY(QVariantList connectedDevices READ connectedDevices NOTIFY connectedDevicesChanged)
    Q_PROPERTY(QVariantList pairedDevices READ pairedDevices NOTIFY pairedDevicesChanged)
    // Devices revoked -- refused already -- that the daemon's saved list still
    // holds, as {deviceId, deviceName}; with the save's PairedStoreState and why
    // it last failed. A daemon started now would take these devices back.
    Q_PROPERTY(QVariantList unsavedRevocations READ unsavedRevocations NOTIFY deviceStoreChanged)
    Q_PROPERTY(int deviceStoreState READ deviceStoreState NOTIFY deviceStoreChanged)
    Q_PROPERTY(QString deviceStoreError READ deviceStoreError NOTIFY deviceStoreChanged)
    // The last device that used a code without ending up paired, as {outcome
    // (a PairingOutcome), deviceName, error}; empty once a device pairs or a new
    // code is asked for.
    Q_PROPERTY(QVariantMap pairingFailure READ pairingFailure NOTIFY pairingFailureChanged)
    // The most bytes of UTF-8 in a paired device's name: PAIRED_DEVICE_NAME_MAX.
    Q_PROPERTY(int deviceNameMaxBytes READ deviceNameMaxBytes CONSTANT)

public:
    explicit RemoteAccessBackend(QObject *parent = nullptr);

    bool enabled() const;
    void setEnabled(bool on);

    int tcpPort() const;
    void setTcpPort(int port);

    QString pairingCode() const;
    int pairingCodeSecondsLeft() const;

    bool remoteActive() const;
    int remoteClientCount() const;
    QVariantList connectedDevices() const;
    QVariantList pairedDevices() const;
    QVariantList unsavedRevocations() const;
    int deviceStoreState() const;
    QString deviceStoreError() const;
    QVariantMap pairingFailure() const;
    int deviceNameMaxBytes() const;

    Q_INVOKABLE void generatePairingCode();
    Q_INVOKABLE void refreshStatus();
    Q_INVOKABLE void refreshDevices();
    Q_INVOKABLE void refreshPairedDevices();
    Q_INVOKABLE void disconnectDevice(int clientFd);
    Q_INVOKABLE void revokeDevice(const QString &deviceId);
    // The name the person gives a paired device on this Mac: control
    // characters become spaces, spaces at either end go, and it is cut to
    // PAIRED_DEVICE_NAME_MAX bytes of UTF-8 at a character's boundary. Empty, or
    // the device's own name, gives it back its own. Sent only when it changes
    // the name the device has; the daemon answers with the list again.
    Q_INVOKABLE void renameDevice(const QString &deviceId, const QString &name);
    // Whether `name` fits in a device's name (PAIRED_DEVICE_NAME_MAX bytes of
    // UTF-8), for a field to stop where the name would be cut.
    Q_INVOKABLE bool deviceNameFits(const QString &name) const;

signals:
    void enabledChanged();
    void tcpPortChanged();
    void pairingCodeChanged();
    void pairingCodeSecondsLeftChanged();
    void remoteActiveChanged();
    void remoteClientCountChanged();
    void connectedDevicesChanged();
    void pairedDevicesChanged();
    void deviceStoreChanged();
    void pairingFailureChanged();

private slots:
    void _onPairingCodeReceived(const QString &code, qint64 expiresAt);
    void _onRemoteStatusReceived(bool active, int count);
    void _onRemoteClientsReceived(const QVariantList &clients);
    void _onPairedDevicesReceived(const QVariantList &devices);
    void _onPairedDevicesStoreReceived(int state, const QString &error,
                                       const QVariantList &unsavedRevocations);
    void _onPairingUsed();
    void _onPairingFailed(int outcome, const QString &deviceName, const QString &error);
    void _updateCountdown();

private:
    void _applyDaemonSettings();

    QSettings _settings;
    bool _enabled;
    int _tcpPort;
    QString _pairingCode;
    qint64 _pairingExpiresAt;
    bool _remoteActive;
    int _remoteClientCount;
    QVariantList _connectedDevices;
    QVariantList _pairedDevices;
    QVariantList _unsavedRevocations;
    int _deviceStoreState;
    QString _deviceStoreError;
    QVariantMap _pairingFailure;
    QTimer *_countdownTimer;
};

#endif // REMOTEACCESSBACKEND_H
