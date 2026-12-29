// Simorgh Welcome — Kirigami first-run app.
//
// Native Qt/Kirigami, never
// Electron; only shortcuts to existing tools, no separate package
// manager. Privileged work (pacman, snapper, simorgh-rollback) runs
// in a visible Konsole window after an in-app confirmation, so the
// user sees exactly which command runs and types their own password
// for sudo. Nothing here runs privileged commands silently.
#include <QDir>
#include <QFile>
#include <QGuiApplication>
#include <QHash>
#include <QHostInfo>
#include <QProcess>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QRegularExpression>
#include <QStandardPaths>
#include <QSysInfo>
#include <QUrl>
#include <QDesktopServices>
#include <QVariantList>
#include <QVariantMap>

class Backend : public QObject {
    Q_OBJECT
    Q_PROPERTY(QString hostname READ hostname CONSTANT)
    Q_PROPERTY(QString kernel READ kernel CONSTANT)
    Q_PROPERTY(QString osName READ osName CONSTANT)
    Q_PROPERTY(QString memory READ memory CONSTANT)
    Q_PROPERTY(QStringList installedPackages READ installedPackages CONSTANT)
    Q_PROPERTY(QVariantList snapshots READ snapshots NOTIFY snapshotsChanged)
    Q_PROPERTY(bool dontShowAgain READ dontShowAgain WRITE setDontShowAgain
                   NOTIFY dontShowAgainChanged)

public:
    explicit Backend(QObject *parent = nullptr) : QObject(parent)
    {
        connect(&m_snapper, &QProcess::finished, this,
                [this](int, QProcess::ExitStatus) { parseSnapshots(); });
        // Async: snapper over D-Bus can take a while to activate;
        // the window must appear first (CI screenshot caught an
        // empty desktop while this blocked the constructor).
        refreshSnapshots();
    }

    QString hostname() const { return QHostInfo::localHostName(); }
    QString kernel() const { return QSysInfo::kernelVersion(); }
    QString osName() const
    {
        QFile f(QStringLiteral("/etc/os-release"));
        if (f.open(QIODevice::ReadOnly | QIODevice::Text)) {
            const QString text = QString::fromUtf8(f.readAll());
            const auto m = QRegularExpression(
                               QStringLiteral("^PRETTY_NAME=\"?([^\"\\n]+)\"?"),
                               QRegularExpression::MultilineOption)
                               .match(text);
            if (m.hasMatch())
                return m.captured(1);
        }
        return QStringLiteral("Simorgh");
    }
    QString memory() const
    {
        QFile f(QStringLiteral("/proc/meminfo"));
        if (f.open(QIODevice::ReadOnly | QIODevice::Text)) {
            const QString text = QString::fromUtf8(f.readAll());
            const auto m = QRegularExpression(
                               QStringLiteral("^MemTotal:\\s+(\\d+) kB"),
                               QRegularExpression::MultilineOption)
                               .match(text);
            if (m.hasMatch()) {
                const double gib = m.captured(1).toDouble() / 1048576.0;
                return QString::number(gib, 'f', 1) + QStringLiteral(" GiB");
            }
        }
        return QStringLiteral("-");
    }
    QStringList installedPackages() const
    {
        if (!m_installed.isEmpty())
            return m_installed;
        QProcess p;
        p.start(QStringLiteral("pacman"), {QStringLiteral("-Qq")});
        if (!p.waitForFinished(10000))
            return {};
        m_installed = QString::fromUtf8(p.readAllStandardOutput())
                          .split(QLatin1Char('\n'), Qt::SkipEmptyParts);
        return m_installed;
    }
    QVariantList snapshots() const { return m_snapshots; }

    static QString markerPath()
    {
        return QStandardPaths::writableLocation(
                   QStandardPaths::ConfigLocation)
            + QStringLiteral("/simorgh-welcome-done");
    }
    bool dontShowAgain() const { return QFile::exists(markerPath()); }
    void setDontShowAgain(bool value)
    {
        if (value) {
            QDir().mkpath(QFileInfo(markerPath()).absolutePath());
            QFile f(markerPath());
            if (f.open(QIODevice::WriteOnly))
                f.write("done\n");
        } else {
            QFile::remove(markerPath());
        }
        emit dontShowAgainChanged();
    }

    Q_INVOKABLE void refreshSnapshots()
    {
        if (m_snapper.state() != QProcess::NotRunning)
            return;
        m_snapper.start(QStringLiteral("snapper"),
                        {QStringLiteral("-c"), QStringLiteral("root"),
                         QStringLiteral("list")});
    }

private:
    void parseSnapshots()
    {
        m_snapshots.clear();
        const QString out =
            QString::fromUtf8(m_snapper.readAllStandardOutput());
        for (const QString &line : out.split(QLatin1Char('\n'))) {
            const QStringList cols = line.split(QRegularExpression(QStringLiteral("[|\\x{2502}]")));
            if (cols.size() < 7)
                continue;
            bool ok = false;
            const int num = cols.at(0).trimmed().toInt(&ok);
            if (!ok || num == 0)
                continue;
            QVariantMap row;
            row[QStringLiteral("number")] = num;
            row[QStringLiteral("date")] = cols.at(3).trimmed();
            row[QStringLiteral("description")] = cols.at(6).trimmed();
            m_snapshots.append(row);
        }
        emit snapshotsChanged();
    }

public:

    // Privileged actions: visible Konsole + sudo, after the QML
    // confirmation dialog. The command is shown in the dialog first.
    Q_INVOKABLE void runInTerminal(const QString &command)
    {
        const QString script = command
            + QStringLiteral("; echo; read -p 'Press Enter to close...' _");
        const bool ok = QProcess::startDetached(
            QStringLiteral("konsole"),
            {QStringLiteral("-e"), QStringLiteral("bash"),
             QStringLiteral("-lc"), script});
        if (!ok) {
            QFile log(QStandardPaths::writableLocation(
                          QStandardPaths::CacheLocation)
                      + QStringLiteral("/simorgh-welcome.log"));
            QDir().mkpath(QFileInfo(log).absolutePath());
            if (log.open(QIODevice::Append | QIODevice::Text))
                log.write("konsole launch failed for: "
                          + command.toUtf8() + "\n");
        }
    }

    // Build the exact command the confirmation dialog shows and the
    // terminal then runs. Package names are validated; post-install
    // actions come from a fixed allowlist keyed by bundle name, so
    // QML can never inject an arbitrary privileged command.
    Q_INVOKABLE QString buildInstallCommand(const QStringList &packages,
                                            const QStringList &actions)
    {
        static const QRegularExpression valid(
            QStringLiteral("^[a-z0-9][a-z0-9@._+-]*$"));
        QStringList safe;
        for (const QString &pkg : packages) {
            if (valid.match(pkg).hasMatch() && !safe.contains(pkg))
                safe.append(pkg);
        }
        if (safe.isEmpty())
            return QString();
        // -Syu, not -S: a fresh install carries snapshot-dated sync
        // databases against rolling mirrors, so plain -S 404s once
        // package files rotate. Full upgrade first is also the only
        // supported Arch path (no partial upgrades).
        QString command = QStringLiteral(
                              "sudo pacman -Syu --noconfirm --needed ")
            + safe.join(QLatin1Char(' '));
        // Bundle setup that must happen right after installing.
        // Group membership needs a re-login to take effect.
        static const QHash<QString, QString> postActions = {
            {QStringLiteral("gaming"),
             QStringLiteral("sudo usermod -aG gamemode \"$USER\"")},
            {QStringLiteral("printer"),
             QStringLiteral("sudo systemctl enable --now cups.service")},
            {QStringLiteral("virtualization"),
             QStringLiteral("sudo systemctl enable --now libvirtd.service"
                            " && sudo usermod -aG libvirt \"$USER\"")},
        };
        for (const QString &action : actions) {
            const auto it = postActions.constFind(action);
            if (it != postActions.constEnd())
                command += QStringLiteral(" && ") + it.value();
        }
        return command;
    }

    Q_INVOKABLE void launch(const QString &program)
    {
        static const QRegularExpression valid(
            QStringLiteral("^[a-z0-9][a-z0-9._+-]*$"));
        if (valid.match(program).hasMatch())
            QProcess::startDetached(program, {});
    }

    Q_INVOKABLE void openUrl(const QString &url)
    {
        const QUrl u(url);
        if (u.scheme() == QStringLiteral("https"))
            QDesktopServices::openUrl(u);
    }

signals:
    void snapshotsChanged();
    void dontShowAgainChanged();

private:
    QVariantList m_snapshots;
    QProcess m_snapper;
    mutable QStringList m_installed;
};

static bool isLiveSession()
{
    // The live ISO autostarts from the same skel; Welcome belongs to
    // the installed system. archiso markers: kernel cmdline and the
    // boot mount. Manual launch from the live desktop still works.
    QFile cmdline(QStringLiteral("/proc/cmdline"));
    if (cmdline.open(QIODevice::ReadOnly)) {
        const QString text = QString::fromUtf8(cmdline.readAll());
        if (text.contains(QStringLiteral("archisobasedir"))
            || text.contains(QStringLiteral("archisolabel")))
            return true;
    }
    return QFile::exists(QStringLiteral("/run/archiso/bootmnt"));
}

int main(int argc, char *argv[])
{
    QGuiApplication app(argc, argv);
    app.setOrganizationName(QStringLiteral("Simorgh"));
    app.setApplicationName(QStringLiteral("simorgh-welcome"));
    app.setApplicationDisplayName(QStringLiteral("Simorgh Welcome"));

    const QStringList args = app.arguments();
    if (args.contains(QStringLiteral("--autostart"))
        && (isLiveSession() || QFile::exists(Backend::markerPath()))) {
        return 0;
    }

    Backend backend;
    QQmlApplicationEngine engine;
    engine.rootContext()->setContextProperty(QStringLiteral("backend"),
                                             &backend);
    engine.load(QUrl(QStringLiteral("qrc:/qml/Main.qml")));
    if (engine.rootObjects().isEmpty())
        return 1;
    return app.exec();
}

#include "main.moc"
