// Simorgh Welcome — Alborz Dawn identity (plum #1A1025, amber
// #F59E0B, cream #FFF3E8), three-feather logo, Vazirmatn first.
// English UI (en_US default) with a Persian toggle; fa_IR users get
// the same app, mirrored. Privileged actions confirm first and run
// visibly in Konsole (see main.cpp) — no silent sudo, ever.
import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

Kirigami.ApplicationWindow {
    id: root
    title: tr("welcomeTitle")
    visible: true // ApplicationWindow defaults to invisible
    width: 980
    height: 760
    minimumWidth: 720
    minimumHeight: 560
    color: "#1a1025"

    property string lang: "en"
    readonly property bool fa: lang === "fa"

    function tr(key) {
        var dict = {
            "welcomeTitle": ["Simorgh Welcome", "خوش‌آمد سیمرغ"],
            "welcome": ["Welcome to Simorgh", "به سیمرغ خوش آمدید"],
            "tagline": ["KDE Plasma · Btrfs snapshots · Persian support",
                        "KDE Plasma · اسنپ‌شات Btrfs · پشتیبانی فارسی"],
            "system": ["Your system", "سیستم شما"],
            "hostname": ["Computer name", "نام رایانه"],
            "kernel": ["Kernel", "هسته"],
            "memory": ["Memory", "حافظه"],
            "update": ["Update system", "به‌روزرسانی سیستم"],
            "updateDesc": ["Runs sudo pacman -Syu in a terminal.",
                           "دستور sudo pacman -Syu را در ترمینال اجرا می‌کند."],
            "optional": ["Optional installs", "نصب‌های اختیاری"],
            "optionalDesc": ["Pick what you want, then install it all in one go. Nothing is installed without your confirmation.",
                             "هرچه می‌خواهید انتخاب کنید تا همه با هم نصب شوند. بدون تأیید شما چیزی نصب نمی‌شود."],
            "installSelected": ["Install selected", "نصب انتخاب‌شده‌ها"],
            "installed": ["installed", "نصب شده"],
            "discover": ["KDE Discover — graphical app store", "KDE Discover — فروشگاه گرافیکی برنامه‌ها"],
            "spectacle": ["Spectacle — screenshots", "Spectacle — عکس از صفحه"],
            "gwenview": ["Gwenview — image viewer", "Gwenview — نمایش عکس"],
            "code": ["Visual Studio Code — editor", "Visual Studio Code — ویرایشگر"],
            "libreoffice": ["LibreOffice — office suite", "LibreOffice — مجموعه اداری"],
            "vlc": ["VLC — media player", "VLC — پخش‌کننده رسانه"],
            "nvidia": ["NVIDIA driver, open kernel modules (reboot after install; Secure Boot is not supported in v1)",
                       "درایور NVIDIA با ماژول‌های هسته باز (بعد از نصب راه‌اندازی مجدد؛ Secure Boot در نسخه ۱ پشتیبانی نمی‌شود)"],
            "gaming": ["Gaming bundle — Steam, GameMode, MangoHud, Lutris (log in again after install)",
                       "بسته گیمینگ — Steam و GameMode و MangoHud و Lutris (بعد از نصب دوباره وارد شوید)"],
            "printer": ["Printer support — CUPS and drivers",
                        "پشتیبانی پرینتر — CUPS و درایورها"],
            "virtualization": ["Virtualization — virt-manager, QEMU, libvirt (log in again after install)",
                               "مجازی‌سازی — virt-manager و QEMU و libvirt (بعد از نصب دوباره وارد شوید)"],
            "creator": ["Creator bundle — OBS Studio, Kdenlive, GIMP",
                        "بسته تولید محتوا — OBS Studio و Kdenlive و GIMP"],
            "backup": ["Pika Backup — home backups",
                       "Pika Backup — پشتیبان‌گیری از پوشه خانه"],
            "snapshots": ["Snapshots", "اسنپ‌شات‌ها"],
            "snapDesc": ["Snapper protects the system root. Rolling back keeps your home folder untouched; reboot afterwards. Kernels on /boot are not rolled back — the linux-lts entry is the fallback.",
                         "Snapper از ریشه سیستم محافظت می‌کند. بازگردانی، پوشه خانه را دست نمی‌زند؛ بعدش راه‌اندازی مجدد کنید. هسته‌های روی /boot بازگردانده نمی‌شوند — گزینه linux-lts جایگزین است."],
            "createSnapshot": ["Create snapshot now", "ساخت اسنپ‌شات"],
            "refresh": ["Refresh", "تازه‌سازی"],
            "rollback": ["Roll back", "بازگردانی"],
            "noSnapshots": ["No snapshots found (manual layouts may not have Snapper set up).",
                            "اسنپ‌شاتی پیدا نشد (در چیدمان دستی ممکن است Snapper تنظیم نشده باشد)."],
            "shortcuts": ["Shortcuts", "میان‌برها"],
            "settings": ["System Settings", "تنظیمات سیستم"],
            "files": ["Files", "فایل‌ها"],
            "terminal": ["Terminal", "ترمینال"],
            "docs": ["Documentation", "مستندات"],
            "archWiki": ["Arch Wiki", "ویکی آرچ"],
            "simorghDocs": ["Simorgh on GitHub", "سیمرغ در گیت‌هاب"],
            "kdeDocs": ["KDE documentation", "مستندات KDE"],
            "dontShow": ["Don't show this again", "دیگر نشان نده"],
            "close": ["Close", "بستن"],
            "confirm": ["Confirm", "تأیید"],
            "cancel": ["Cancel", "لغو"],
            "confirmInstall": ["Update the system and install these packages with pacman?", "سیستم به‌روز و این بسته‌ها با pacman نصب شوند؟"],
            "confirmUpdate": ["Update the whole system now?", "کل سیستم همین حالا به‌روز شود؟"],
            "confirmSnapshot": ["Create a snapshot of the system root now?", "همین حالا از ریشه سیستم اسنپ‌شات گرفته شود؟"],
            "confirmRollback": ["Roll the system root back to snapshot %1? Your home folder is not touched. Reboot afterwards.",
                                "ریشه سیستم به اسنپ‌شات %1 برگردد؟ پوشه خانه دست نمی‌خورد. بعدش راه‌اندازی مجدد کنید."],
            "langButton": ["فارسی", "English"]
        };
        var entry = dict[key];
        return entry ? entry[fa ? 1 : 0] : key;
    }

    // Optional-install catalogue: label key -> pacman packages.
    // Multi-select pattern (several apps, one install action).
    property var catalogue: [
        { key: "discover", pkgs: ["discover"] },
        { key: "spectacle", pkgs: ["spectacle"] },
        { key: "gwenview", pkgs: ["gwenview"] },
        { key: "code", pkgs: ["code"] },
        { key: "libreoffice", pkgs: ["libreoffice-fresh"] },
        { key: "vlc", pkgs: ["vlc"] },
        { key: "nvidia", pkgs: ["nvidia-open", "nvidia-open-lts", "nvidia-utils"] },
        { key: "gaming", pkgs: ["steam", "gamemode", "mangohud", "lutris"], action: "gaming" },
        { key: "printer", pkgs: ["cups", "system-config-printer", "gutenprint"], action: "printer" },
        { key: "virtualization", pkgs: ["virt-manager", "qemu-desktop", "libvirt", "dnsmasq", "edk2-ovmf"], action: "virtualization" },
        { key: "creator", pkgs: ["obs-studio", "kdenlive", "gimp"] },
        { key: "backup", pkgs: ["pika-backup"] }
    ]
    property var selected: ({})

    function selectedPackages() {
        var out = [];
        for (var i = 0; i < catalogue.length; i++) {
            if (selected[catalogue[i].key])
                out = out.concat(catalogue[i].pkgs);
        }
        return out;
    }
    function selectedActions() {
        var out = [];
        for (var i = 0; i < catalogue.length; i++) {
            if (selected[catalogue[i].key] && catalogue[i].action)
                out.push(catalogue[i].action);
        }
        return out;
    }
    function isInstalled(pkgs) {
        for (var i = 0; i < pkgs.length; i++) {
            if (backend.installedPackages.indexOf(pkgs[i]) < 0)
                return false;
        }
        return true;
    }

    property string pendingCommand: ""
    property var pendingPackages: []

    Kirigami.PromptDialog {
        id: confirmDialog
        title: root.tr("confirm")
        standardButtons: Kirigami.Dialog.Ok | Kirigami.Dialog.Cancel
        onAccepted: {
            if (root.pendingPackages.length > 0)
                backend.installPackages(root.pendingPackages);
            else if (root.pendingCommand !== "")
                backend.runInTerminal(root.pendingCommand);
            root.pendingPackages = [];
            root.pendingCommand = "";
        }
        onRejected: {
            root.pendingPackages = [];
            root.pendingCommand = "";
        }
    }
    function confirm(text, command, packages) {
        confirmDialog.subtitle = text;
        pendingCommand = command || "";
        pendingPackages = packages || [];
        confirmDialog.open();
    }

    pageStack.initialPage: Kirigami.ScrollablePage {
        title: root.tr("welcomeTitle")
        LayoutMirroring.enabled: root.fa
        LayoutMirroring.childrenInherit: true
        background: Rectangle { color: "#1a1025" }

        actions: [
            Kirigami.Action {
                text: root.tr("langButton")
                icon.name: "globe"
                onTriggered: root.lang = root.fa ? "en" : "fa"
            }
        ]

        ColumnLayout {
            width: parent.width
            spacing: Kirigami.Units.largeSpacing

            // Header: logo + wordmark over the dawn gradient.
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 150
                radius: Kirigami.Units.largeSpacing
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0.0; color: "#1a1025" }
                    GradientStop { position: 0.65; color: "#3a1c4d" }
                    GradientStop { position: 1.0; color: "#7a3b12" }
                }
                RowLayout {
                    anchors.fill: parent
                    anchors.margins: Kirigami.Units.largeSpacing * 1.5
                    spacing: Kirigami.Units.largeSpacing * 1.5
                    Image {
                        source: "file:///usr/share/pixmaps/simorgh-logo.png"
                        Layout.preferredWidth: 96
                        Layout.preferredHeight: 96
                        fillMode: Image.PreserveAspectFit
                        smooth: true
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        Controls.Label {
                            text: root.tr("welcome")
                            font.family: "Vazirmatn"
                            font.pixelSize: 30
                            font.bold: true
                            color: "#fff3e8"
                        }
                        Controls.Label {
                            text: root.tr("tagline")
                            font.family: "Vazirmatn"
                            font.pixelSize: 15
                            color: "#f5c877"
                        }
                    }
                }
            }

            // System info + update shortcut.
            Kirigami.Card {
                Layout.fillWidth: true
                header: Kirigami.Heading {
                    text: root.tr("system")
                    level: 2
                    font.family: "Vazirmatn"
                    color: "#fff3e8"
                    padding: Kirigami.Units.largeSpacing
                }
                contentItem: ColumnLayout {
                    spacing: Kirigami.Units.smallSpacing
                    Controls.Label {
                        text: backend.osName + "  ·  " + root.tr("hostname")
                              + ": " + backend.hostname
                        font.family: "Vazirmatn"
                        color: "#fff3e8"
                        wrapMode: Text.WordWrap
                        Layout.fillWidth: true
                    }
                    Controls.Label {
                        text: root.tr("kernel") + ": " + backend.kernel
                              + "  ·  " + root.tr("memory") + ": "
                              + backend.memory
                        font.family: "Vazirmatn"
                        color: "#d8c9e8"
                        wrapMode: Text.WordWrap
                        Layout.fillWidth: true
                    }
                    Controls.Button {
                        text: root.tr("update")
                        icon.name: "system-software-update"
                        onClicked: root.confirm(root.tr("confirmUpdate")
                                                + "\n\nsudo pacman -Syu",
                                                "sudo pacman -Syu", [])
                    }
                    Controls.Label {
                        text: root.tr("updateDesc")
                        font.family: "Vazirmatn"
                        color: "#a898b8"
                        wrapMode: Text.WordWrap
                        Layout.fillWidth: true
                    }
                }
            }

            // Optional installs, multi-select.
            Kirigami.Card {
                Layout.fillWidth: true
                header: Kirigami.Heading {
                    text: root.tr("optional")
                    level: 2
                    font.family: "Vazirmatn"
                    color: "#fff3e8"
                    padding: Kirigami.Units.largeSpacing
                }
                contentItem: ColumnLayout {
                    spacing: Kirigami.Units.smallSpacing
                    Controls.Label {
                        text: root.tr("optionalDesc")
                        font.family: "Vazirmatn"
                        color: "#d8c9e8"
                        wrapMode: Text.WordWrap
                        Layout.fillWidth: true
                    }
                    Repeater {
                        model: root.catalogue
                        delegate: Controls.CheckBox {
                            required property var modelData
                            readonly property bool already: root.isInstalled(modelData.pkgs)
                            text: root.tr(modelData.key)
                                  + (already ? "  (" + root.tr("installed") + ")" : "")
                            font.family: "Vazirmatn"
                            enabled: !already
                            onToggled: {
                                var next = Object.assign({}, root.selected);
                                next[modelData.key] = checked;
                                root.selected = next;
                            }
                        }
                    }
                    Controls.Button {
                        id: installButton
                        text: root.tr("installSelected")
                        icon.name: "download"
                        enabled: root.selectedPackages().length > 0
                        onClicked: {
                            var command = backend.buildInstallCommand(
                                root.selectedPackages(),
                                root.selectedActions());
                            root.confirm(root.tr("confirmInstall") + "\n\n"
                                         + command,
                                         command, []);
                        }
                    }
                }
            }

            // Snapshot management (Snapper + simorgh-rollback).
            Kirigami.Card {
                Layout.fillWidth: true
                header: Kirigami.Heading {
                    text: root.tr("snapshots")
                    level: 2
                    font.family: "Vazirmatn"
                    color: "#fff3e8"
                    padding: Kirigami.Units.largeSpacing
                }
                contentItem: ColumnLayout {
                    spacing: Kirigami.Units.smallSpacing
                    Controls.Label {
                        text: root.tr("snapDesc")
                        font.family: "Vazirmatn"
                        color: "#d8c9e8"
                        wrapMode: Text.WordWrap
                        Layout.fillWidth: true
                    }
                    Controls.Label {
                        visible: backend.snapshots.length === 0
                        text: root.tr("noSnapshots")
                        font.family: "Vazirmatn"
                        color: "#a898b8"
                        wrapMode: Text.WordWrap
                        Layout.fillWidth: true
                    }
                    Repeater {
                        model: backend.snapshots
                        delegate: RowLayout {
                            required property var modelData
                            Layout.fillWidth: true
                            Controls.Label {
                                Layout.fillWidth: true
                                text: "#" + modelData.number + "  "
                                      + modelData.description + "  ·  "
                                      + modelData.date
                                font.family: "Vazirmatn"
                                color: "#fff3e8"
                                elide: Text.ElideRight
                            }
                            Controls.Button {
                                text: root.tr("rollback")
                                icon.name: "edit-undo"
                                onClicked: root.confirm(
                                    root.tr("confirmRollback")
                                        .arg(modelData.number)
                                    + "\n\nsudo simorgh-rollback "
                                    + modelData.number,
                                    "sudo simorgh-rollback "
                                    + modelData.number + " --yes", [])
                            }
                        }
                    }
                    RowLayout {
                        Controls.Button {
                            text: root.tr("createSnapshot")
                            icon.name: "camera-photo"
                            onClicked: root.confirm(
                                root.tr("confirmSnapshot")
                                + "\n\nsudo snapper -c root create "
                                + "--description manual",
                                "sudo snapper -c root create "
                                + "--description manual", [])
                        }
                        Controls.Button {
                            text: root.tr("refresh")
                            icon.name: "view-refresh"
                            onClicked: backend.refreshSnapshots()
                        }
                    }
                }
            }

            // Shortcuts to existing tools + documentation links.
            Kirigami.Card {
                Layout.fillWidth: true
                header: Kirigami.Heading {
                    text: root.tr("shortcuts")
                    level: 2
                    font.family: "Vazirmatn"
                    color: "#fff3e8"
                    padding: Kirigami.Units.largeSpacing
                }
                contentItem: Flow {
                    spacing: Kirigami.Units.smallSpacing
                    Controls.Button {
                        text: root.tr("settings")
                        icon.name: "configure"
                        onClicked: backend.launch("systemsettings")
                    }
                    Controls.Button {
                        text: root.tr("files")
                        icon.name: "folder"
                        onClicked: backend.launch("dolphin")
                    }
                    Controls.Button {
                        text: root.tr("terminal")
                        icon.name: "utilities-terminal"
                        onClicked: backend.launch("konsole")
                    }
                    Controls.Button {
                        text: root.tr("archWiki")
                        icon.name: "help-contents"
                        onClicked: backend.openUrl("https://wiki.archlinux.org/")
                    }
                    Controls.Button {
                        text: root.tr("simorghDocs")
                        icon.name: "globe"
                        onClicked: backend.openUrl("https://github.com/mmdos32/simorgh")
                    }
                    Controls.Button {
                        text: root.tr("kdeDocs")
                        icon.name: "help-contents"
                        onClicked: backend.openUrl("https://docs.kde.org/")
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                Controls.CheckBox {
                    text: root.tr("dontShow")
                    font.family: "Vazirmatn"
                    checked: backend.dontShowAgain
                    onToggled: backend.dontShowAgain = checked
                }
                Item { Layout.fillWidth: true }
                Controls.Button {
                    text: root.tr("close")
                    icon.name: "window-close"
                    onClicked: root.close()
                }
            }
        }
    }
}
