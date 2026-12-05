import Foundation

public enum T3Paths {
    // shortcut: only T3 Code's default data folder, read `T3CODE_HOME` if someone moves it.
    public static var userdata: URL { FileManager.default.homeDirectoryForCurrentUser.appending(path: ".t3/userdata") }
}
