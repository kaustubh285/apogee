import Foundation

/// Apogee's files hold your snippets, links and settings, so only you may read them: the folder is
/// `0700` and each file `0600`. (Atomic writes create a new file, so the mode is set again every time.)
public enum PrivateFile {
    public static func write(_ data: Data, to url: URL) {
        let folder = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: 0o700])
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
        try? data.write(to: url, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    /// Tightens a folder and everything in it that was created before this existed (`0644` files).
    /// Files get `0600`; subfolders `0700` (a folder without its execute bit cannot be opened).
    public static func lockDown(folder: URL) {
        let fm = FileManager.default
        guard fm.fileExists(atPath: folder.path) else { return }
        try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
        for name in (try? fm.contentsOfDirectory(atPath: folder.path)) ?? [] {
            let path = folder.appendingPathComponent(name).path
            var isFolder: ObjCBool = false
            fm.fileExists(atPath: path, isDirectory: &isFolder)
            try? fm.setAttributes([.posixPermissions: isFolder.boolValue ? 0o700 : 0o600], ofItemAtPath: path)
        }
    }

    /// True for the only addresses Apogee opens for you: web pages.
    public static func isWebURL(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return false }
        return url.host?.isEmpty == false
    }
}
