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
#include "remoteaccessbackend.h"
#include "daemonlauncher.h"
#include "DaemonClient.h"

#include <QTimer>
#include <QDateTime>
#include <QDebug>

#include <thread>

using Konsole::DaemonClient;

RemoteAccessBackend::RemoteAccessBackend(QObject *parent)
    : QObject(parent)
    , _settings()
    , _enabled(_settings.value("remoteAccess/enabled", false).toBool())
    , _tcpPort(_settings.value("remoteAccess/tcpPort", 4850).toInt())
    , _pairingExpiresAt(0)
    , _remoteActive(false)
    , _remoteClientCount(0)
    , _deviceStoreState(PAIRED_STORE_SAVED)
    , _countdownTimer(new QTimer(this))
{
    _countdownTimer->setInterval(1000);
    connect(_countdownTimer, &QTimer::timeout, this, &RemoteAccessBackend::_updateCountdown);

    auto *dc = DaemonClient::instance();
    connect(dc, &DaemonClient::pairingCodeReceived,
            this, &RemoteAccessBackend::_onPairingCodeReceived);
    connect(dc, &DaemonClient::remoteStatusReceived,
            this, &RemoteAccessBackend::_onRemoteStatusReceived);
    connect(dc, &DaemonClient::remoteClientsReceived,
            this, &RemoteAccessBackend::_onRemoteClientsReceived);
    connect(dc, &DaemonClient::pairedDevicesReceived,
            this, &RemoteAccessBackend::_onPairedDevicesReceived);
    connect(dc, &DaemonClient::pairedDevicesStoreReceived,
            this, &RemoteAccessBackend::_onPairedDevicesStoreReceived);
    connect(dc, &DaemonClient::pairingUsed,
            this, &RemoteAccessBackend::_onPairingUsed);
    connect(dc, &DaemonClient::pairingFailed,
            this, &RemoteAccessBackend::_onPairingFailed);

    // Query status once the daemon connection is ready
    connect(dc, &DaemonClient::connected, this, [this]() {
        if (_enabled) {
            QTimer::singleShot(200, this, [this]() {
                refreshStatus();
                refreshDevices();
                refreshPairedDevices();
            });
        }
    });

    // If daemon is already connected, query status immediately
    if (dc->isConnected() && _enabled) {
        QTimer::singleShot(200, this, [this]() {
            refreshStatus();
            refreshDevices();
            refreshPairedDevices();
        });
    }
}

bool RemoteAccessBackend::enabled() const
{
    return _enabled;
}

void RemoteAccessBackend::setEnabled(bool on)
{
    if (_enabled == on)
        return;
    _enabled = on;
    _settings.setValue("remoteAccess/enabled", on);
    emit enabledChanged();

    // Clear pairing code when disabling
    if (!on && !_pairingCode.isEmpty()) {
        _pairingCode.clear();
        _pairingExpiresAt = 0;
        _countdownTimer->stop();
        emit pairingCodeChanged();
        emit pairingCodeSecondsLeftChanged();
    }

    _applyDaemonSettings();
}

int RemoteAccessBackend::tcpPort() const
{
    return _tcpPort;
}

void RemoteAccessBackend::setTcpPort(int port)
{
    if (port < 1 || port > 65535 || port == _tcpPort)
        return;
    _tcpPort = port;
    _settings.setValue("remoteAccess/tcpPort", port);
    emit tcpPortChanged();

    // Restart daemon if remote access is enabled to apply new port
    if (_enabled)
        _applyDaemonSettings();
}

QString RemoteAccessBackend::pairingCode() const
{
    return _pairingCode;
}

int RemoteAccessBackend::pairingCodeSecondsLeft() const
{
    if (_pairingExpiresAt <= 0)
        return 0;
    qint64 now = QDateTime::currentSecsSinceEpoch();
    int left = static_cast<int>(_pairingExpiresAt - now);
    return left > 0 ? left : 0;
}

bool RemoteAccessBackend::remoteActive() const
{
    return _remoteActive;
}

int RemoteAccessBackend::remoteClientCount() const
{
    return _remoteClientCount;
}

QVariantList RemoteAccessBackend::connectedDevices() const
{
    return _connectedDevices;
}

QVariantList RemoteAccessBackend::pairedDevices() const
{
    return _pairedDevices;
}

QVariantList RemoteAccessBackend::unsavedRevocations() const
{
    return _unsavedRevocations;
}

int RemoteAccessBackend::deviceStoreState() const
{
    return _deviceStoreState;
}

QString RemoteAccessBackend::deviceStoreError() const
{
    return _deviceStoreError;
}

QVariantMap RemoteAccessBackend::pairingFailure() const
{
    return _pairingFailure;
}

void RemoteAccessBackend::generatePairingCode()
{
    auto *dc = DaemonClient::instance();
    if (!dc->isConnected()) {
        qWarning() << "RemoteAccessBackend: cannot generate pairing code, not connected to daemon";
        return;
    }
    // A new code is a new attempt: the last one's failure is no longer news.
    if (!_pairingFailure.isEmpty()) {
        _pairingFailure.clear();
        emit pairingFailureChanged();
    }
    dc->sendPairingCodeRequest();
}

void RemoteAccessBackend::refreshStatus()
{
    auto *dc = DaemonClient::instance();
    if (!dc->isConnected())
        return;
    dc->sendRemoteStatusRequest();
}

void RemoteAccessBackend::refreshDevices()
{
    auto *dc = DaemonClient::instance();
    if (!dc->isConnected())
        return;
    dc->sendRemoteClientsRequest();
}

void RemoteAccessBackend::refreshPairedDevices()
{
    auto *dc = DaemonClient::instance();
    if (!dc->isConnected())
        return;
    dc->sendPairedDevicesRequest();
}

void RemoteAccessBackend::disconnectDevice(int clientFd)
{
    auto *dc = DaemonClient::instance();
    if (!dc->isConnected())
        return;
    dc->sendDisconnectClient(clientFd);
}

void RemoteAccessBackend::revokeDevice(const QString &deviceId)
{
    auto *dc = DaemonClient::instance();
    if (!dc->isConnected())
        return;
    dc->sendRevokeDevice(deviceId);
}

void RemoteAccessBackend::renameDevice(const QString &deviceId, const QString &name)
{
    auto *dc = DaemonClient::instance();
    if (!dc->isConnected())
        return;
    // As the daemon takes it (auth_custom_name_valid): no control character
    // (C0, DEL, C1: QChar::Other_Control), no space at either end, at most
    // PAIRED_DEVICE_NAME_MAX bytes.
    QString clean = name;
    for (QChar &c : clean) {
        if (c.category() == QChar::Other_Control)
            c = QLatin1Char(' ');
    }
    clean = clean.trimmed();
    QByteArray utf8 = clean.toUtf8();
    if (utf8.size() > qsizetype(PAIRED_DEVICE_NAME_MAX)) {
        qsizetype cut = qsizetype(PAIRED_DEVICE_NAME_MAX);
        while (cut > 0 && (static_cast<uchar>(utf8.at(cut)) & 0xC0) == 0x80)
            --cut;   // utf8[cut] goes on with the character before it
        clean = QString::fromUtf8(utf8.left(cut)).trimmed();
    }
    for (const QVariant &v : std::as_const(_pairedDevices)) {
        const QVariantMap device = v.toMap();
        if (device.value(QStringLiteral("deviceId")).toString() != deviceId)
            continue;
        // Its own name back is no name of the person's: the device keeps going
        // by its own, should it pair again under another.
        if (clean == device.value(QStringLiteral("ownName")).toString())
            clean.clear();
        if (clean != device.value(QStringLiteral("customName")).toString())
            dc->sendDeviceRename(deviceId, clean);
        return;
    }
}

bool RemoteAccessBackend::deviceNameFits(const QString &name) const
{
    return name.toUtf8().size() <= qsizetype(PAIRED_DEVICE_NAME_MAX);
}

int RemoteAccessBackend::deviceNameMaxBytes() const
{
    return int(PAIRED_DEVICE_NAME_MAX);
}

void RemoteAccessBackend::_onPairingCodeReceived(const QString &code, qint64 expiresAt)
{
    _pairingCode = code;
    _pairingExpiresAt = expiresAt;
    emit pairingCodeChanged();
    emit pairingCodeSecondsLeftChanged();

    // Start countdown timer
    _countdownTimer->start();
}

void RemoteAccessBackend::_onRemoteStatusReceived(bool active, int count)
{
    if (_remoteActive != active) {
        _remoteActive = active;
        emit remoteActiveChanged();
    }
    if (_remoteClientCount != count) {
        _remoteClientCount = count;
        emit remoteClientCountChanged();

        // Auto-refresh the device list when the count changes
        // (e.g. remote device connected or disconnected)
        refreshDevices();
        refreshPairedDevices();
    }
}

void RemoteAccessBackend::_onRemoteClientsReceived(const QVariantList &clients)
{
    _connectedDevices = clients;
    emit connectedDevicesChanged();
}

void RemoteAccessBackend::_onPairedDevicesReceived(const QVariantList &devices)
{
    _pairedDevices = devices;
    emit pairedDevicesChanged();
}

void RemoteAccessBackend::_onPairedDevicesStoreReceived(int state, const QString &error,
                                                        const QVariantList &unsavedRevocations)
{
    if (_deviceStoreState == state && _deviceStoreError == error &&
        _unsavedRevocations == unsavedRevocations)
        return;
    _deviceStoreState = state;
    _deviceStoreError = error;
    _unsavedRevocations = unsavedRevocations;
    emit deviceStoreChanged();
}

void RemoteAccessBackend::_onPairingUsed()
{
    // Pairing code was consumed — clear the countdown
    _pairingCode.clear();
    _pairingExpiresAt = 0;
    _countdownTimer->stop();
    emit pairingCodeChanged();
    emit pairingCodeSecondsLeftChanged();

    // Paired, unless _onPairingFailed says otherwise right after.
    if (!_pairingFailure.isEmpty()) {
        _pairingFailure.clear();
        emit pairingFailureChanged();
    }

    // Refresh paired devices to show the newly paired device
    refreshPairedDevices();
}

void RemoteAccessBackend::_onPairingFailed(int outcome, const QString &deviceName, const QString &error)
{
    _pairingFailure.clear();
    _pairingFailure[QStringLiteral("outcome")] = outcome;
    _pairingFailure[QStringLiteral("deviceName")] = deviceName;
    _pairingFailure[QStringLiteral("error")] = error;
    emit pairingFailureChanged();
}

void RemoteAccessBackend::_updateCountdown()
{
    int left = pairingCodeSecondsLeft();
    emit pairingCodeSecondsLeftChanged();

    if (left <= 0) {
        _countdownTimer->stop();
        _pairingCode.clear();
        _pairingExpiresAt = 0;
        emit pairingCodeChanged();
    }
}

void RemoteAccessBackend::_applyDaemonSettings()
{
    QStringList extraArgs;
    if (_enabled) {
        extraArgs << "--remote-access";
        if (_tcpPort != 4850)
            extraArgs << "--tcp-port" << QString::number(_tcpPort);
    }

    // WARNING: restartDaemon() kills all active sessions and blocks for up to
    // ~2.2 seconds (msleep polling). We run it on a background thread so the
    // UI stays responsive. The blocking nature and session destruction are
    // still undesirable — the proper fix is a runtime protocol message
    // (e.g. MSG_SET_REMOTE_ACCESS) so the daemon can toggle its TCP listener
    // without restarting.
    // TODO: Add a daemon protocol message to enable/disable remote access at
    // runtime, eliminating the need to restart the daemon and kill sessions.
    std::thread([extraArgs]() {
        DaemonLauncher::restartDaemon(extraArgs);
    }).detach();

    // Reconnect after restart — give the background thread enough time
    QTimer::singleShot(3000, this, [this]() {
        auto *dc = DaemonClient::instance();
        dc->disconnectFromDaemon();
        dc->connectToDaemon();

        // Query fresh status
        QTimer::singleShot(500, this, [this]() {
            refreshStatus();
        });
    });
}
