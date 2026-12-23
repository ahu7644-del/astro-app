import Foundation

/// Return and Space choose the marked line of an open menu, and that line can be "Move to Trash".
enum OpenMenu {
    /// Arrows and letters mark another line.
    static func moves(_ action: Action) -> Bool {
        switch action { case .keys, .type: true; default: false }
    }

    /// Nil when no menu is open, or when `action` chooses nothing in it.
    static func check(_ action: Action, in scene: Scene, moved: Bool) -> Safety.Verdict? {
        // An open menu is read before everything else. Menu items further down belong to a web page.
        guard scene.elements.first?.role == "menu item" else { return nil }
        if let f = scene.focused, Safety.isText(f), !scene.cursorIsLost { return nil }
        switch action {
        case .keys(let k) where ["return", "space"].contains(k.key): break
        case .type(let t) where t.contains(where: \.isNewline): break
        default: return nil
        }
        if moved { return .look }
        // `Safety` has judged the marked line by its name.
        if scene.focused?.role == "menu item" { return nil }
        return .ask("Choose the marked line of the open menu in \(scene.app)")
    }
}
