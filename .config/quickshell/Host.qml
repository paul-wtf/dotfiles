pragma Singleton
import Quickshell
import Quickshell.Io

Singleton {
    // Read blocking: a late answer would show the desktop layout on the laptop first.
    readonly property bool isLaptop: hostnameFile.text().trim() === "paul-laptop"

    FileView {
        id: hostnameFile
        path: "/etc/hostname"
        blockLoading: true
    }
}
