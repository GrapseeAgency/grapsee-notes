import SwiftUI

// No notebook migration: appearance is a separate, default-on design family.
// The root binds its persisted preference into the environment. Descendants
// keep their navigation and editing identities; no theme-keyed root subtree.
private struct GrapseePaperEnabledKey: EnvironmentKey {
    static let defaultValue = true
}

extension EnvironmentValues {
    var grapseePaperEnabled: Bool {
        get { self[GrapseePaperEnabledKey.self] }
        set { self[GrapseePaperEnabledKey.self] = newValue }
    }
}
