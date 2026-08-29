import Cocoa
import FinderSync

/// 一个右键菜单项：菜单标题 + 目标 App 路径 + 打开策略
private struct TargetApp {
    let title: String
    let appPath: String
    /// true 时，选中的若是文件就改用它所在的文件夹。
    /// 终端必须这样，否则会把文件本身当命令执行。
    let folderOnly: Bool
}

@objc(FinderExt)
class FinderExt: FIFinderSync {

    private let apps: [TargetApp] = [
        TargetApp(title: "用 VSCode 打开",
                  appPath: "/Applications/Visual Studio Code.app",
                  folderOnly: false),
        TargetApp(title: "在终端中打开",
                  appPath: "/System/Applications/Utilities/Terminal.app",
                  folderOnly: true),
    ]

    override init() {
        super.init()
        // 监控整个磁盘，菜单才能在任意路径下出现
        FIFinderSyncController.default().directoryURLs = [URL(fileURLWithPath: "/")]
    }

    override func menu(for menuKind: FIMenuKind) -> NSMenu {
        let menu = NSMenu(title: "")
        for (index, app) in apps.enumerated() where FileManager.default.fileExists(atPath: app.appPath) {
            let item = menu.addItem(withTitle: app.title,
                                    action: #selector(open(_:)),
                                    keyEquivalent: "")
            item.tag = index
            item.image = icon(for: app.appPath)
        }
        return menu
    }

    @objc private func open(_ sender: NSMenuItem) {
        guard apps.indices.contains(sender.tag) else { return }
        let app = apps[sender.tag]

        let urls = targets().map { app.folderOnly ? enclosingDirectory(of: $0) : $0 }
        guard !urls.isEmpty else { return }

        NSWorkspace.shared.open(urls,
                                withApplicationAt: URL(fileURLWithPath: app.appPath),
                                configuration: NSWorkspace.OpenConfiguration())
    }

    /// 选中项优先；在窗口空白处右键时没有选中项，退回当前所在文件夹
    private func targets() -> [URL] {
        let controller = FIFinderSyncController.default()
        if let selected = controller.selectedItemURLs(), !selected.isEmpty {
            return selected
        }
        if let current = controller.targetedURL() {
            return [current]
        }
        return []
    }

    private func enclosingDirectory(of url: URL) -> URL {
        var isDirectory: ObjCBool = false
        FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)
        return isDirectory.boolValue ? url : url.deletingLastPathComponent()
    }

    /// 直接取目标 App 自己的图标，省掉打包图片资源，换 App 也不用换图
    private func icon(for appPath: String) -> NSImage {
        let image = NSWorkspace.shared.icon(forFile: appPath)
        image.size = NSSize(width: 16, height: 16)
        return image
    }
}
