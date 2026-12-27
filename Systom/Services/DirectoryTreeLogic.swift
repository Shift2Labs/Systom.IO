import Foundation

/// Pure helpers for the middle-pane directory tree: stable identities, child
/// filtering, and expansion bookkeeping that must stay consistent across
/// SwiftUI updates (collapse must not race identity/children mutations).
enum DirectoryTreeLogic {
    /// Canonical identity for tree rows and cache keys — standardized path.
    /// Prefer this over raw `URL` equality (trailing slash / file-ref variants).
    static func stableID(for url: URL) -> String {
        url.standardizedFileURL.path
    }

    /// Tree re-roots under Home when browsing there; otherwise under `/`.
    static func treeRoot(current: URL, home: URL) -> URL {
        let homePath = home.standardizedFileURL.path
        let currentPath = current.standardizedFileURL.path
        if currentPath == homePath || currentPath.hasPrefix(homePath + "/") {
            return home.standardizedFileURL
        }
        return URL(fileURLWithPath: "/")
    }

    /// Directories shown as expandable tree children.
    static func directoryChildren(from nodes: [FileNode], hideHidden: Bool) -> [FileNode] {
        nodes.filter { node in
            guard node.isDirectory else { return false }
            if hideHidden, node.isHidden { return false }
            return true
        }
    }

    /// True when every node has a distinct `stableID`.
    static func hasUniqueStableIDs(_ nodes: [FileNode]) -> Bool {
        var seen = Set<String>()
        for node in nodes {
            let id = stableID(for: node.url)
            if !seen.insert(id).inserted {
                return false
            }
        }
        return true
    }

    /// Keep first occurrence per stable path; drop later duplicates.
    static func deduplicatedByStableID(_ nodes: [FileNode]) -> [FileNode] {
        var seen = Set<String>()
        var result: [FileNode] = []
        result.reserveCapacity(nodes.count)
        for node in nodes {
            let id = stableID(for: node.url)
            guard seen.insert(id).inserted else { continue }
            result.append(node)
        }
        return result
    }

    /// Apply a children reload: always store a concrete array after a completed
    /// load, dedupe by stable path ID, and reuse `previous` when fully equal so
    /// identical watcher snapshots do not republish mid-collapse. Metadata
    /// changes still replace the array (FileNode equality is value-based).
    static func updatedChildren(
        previous: [FileNode]?,
        incoming: [FileNode]
    ) -> [FileNode] {
        let next = deduplicatedByStableID(incoming)
        if let previous, previous == next {
            return previous
        }
        return next
    }

    /// Expansion set transition. Returns the new set and whether watches should
    /// be resynced. Collapse does not clear cached children.
    static func applyingExpansion(
        _ expanded: Set<URL>,
        url: URL,
        expanded shouldExpand: Bool
    ) -> (expanded: Set<URL>, didChange: Bool, shouldLoadChildren: Bool) {
        let key = url.standardizedFileURL
        var next = expanded
        if shouldExpand {
            let inserted = next.insert(key).inserted
            return (next, inserted, inserted)
        } else {
            let removed = next.remove(key) != nil
            return (next, removed, false)
        }
    }

    /// Path prefix check that does not treat `/Users/foo` as an ancestor of
    /// `/Users/foobar`.
    static func isAncestor(_ ancestor: URL, of url: URL) -> Bool {
        let a = ancestor.standardizedFileURL.path
        let b = url.standardizedFileURL.path
        if a == "/" {
            return b != "/"
        }
        return b == a || b.hasPrefix(a + "/")
    }

    /// Base leading inset per nesting level at 100% zoom (points).
    /// Matches typical AppKit outline / sidebar tree indentation.
    static let baseIndentPerLevel: CGFloat = 14

    /// Absolute leading inset for a row at `depth` (0 = root). Scales with zoom.
    static func leadingIndent(depth: Int, zoom: Double) -> CGFloat {
        let levels = max(0, depth)
        let z = ZoomLogic.clamp(zoom)
        return CGFloat(levels) * baseIndentPerLevel * CGFloat(z)
    }

    /// Indent added for one nested child level (used with nested DisclosureGroups
    /// so padding accumulates correctly: depth N → N × per-level).
    static func nestedChildIndent(zoom: Double) -> CGFloat {
        leadingIndent(depth: 1, zoom: zoom)
    }
}
