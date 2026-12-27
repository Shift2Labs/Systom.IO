import Foundation

extension SystomLogicTests {
    private static func treeNode(
        path: String,
        name: String,
        isDirectory: Bool,
        isHidden: Bool = false,
        size: Int64? = 1
    ) -> FileNode {
        FileNode(
            url: URL(fileURLWithPath: path),
            name: name,
            isDirectory: isDirectory,
            size: size,
            modified: nil,
            isHidden: isHidden,
            isSymbolicLink: false,
            symbolicLinkDestination: nil,
            kind: isDirectory ? "Folder" : "Document",
            isUbiquitous: false,
            cloudDownloadState: .local
        )
    }

    static func testDirectoryTreeStableIDs() {
        let a = URL(fileURLWithPath: "/Users/demo/Documents")
        let b = URL(fileURLWithPath: "/Users/demo/Documents/")
        let c = URL(fileURLWithPath: "/Users/demo/Documents/../Documents")

        expect(
            DirectoryTreeLogic.stableID(for: a) == DirectoryTreeLogic.stableID(for: b),
            "trailing slash shares stable ID"
        )
        expect(
            DirectoryTreeLogic.stableID(for: a) == DirectoryTreeLogic.stableID(for: c),
            "standardized path shares stable ID"
        )
        expect(
            DirectoryTreeLogic.stableID(for: a) == "/Users/demo/Documents",
            "stable ID is standardized path string"
        )

        let node = treeNode(path: a.path, name: "Documents", isDirectory: true)
        expect(node.id == DirectoryTreeLogic.stableID(for: a), "FileNode.id uses stable path")
    }

    static func testDirectoryTreeUniqueIDsAndDedup() {
        let docs = treeNode(path: "/tmp/tree/Docs", name: "Docs", isDirectory: true)
        let docsDup = treeNode(path: "/tmp/tree/Docs/", name: "Docs", isDirectory: true)
        let pics = treeNode(path: "/tmp/tree/Pics", name: "Pics", isDirectory: true)
        let file = treeNode(path: "/tmp/tree/readme.txt", name: "readme.txt", isDirectory: false)

        expect(DirectoryTreeLogic.hasUniqueStableIDs([docs, pics]), "distinct folders unique")
        expect(
            !DirectoryTreeLogic.hasUniqueStableIDs([docs, docsDup]),
            "duplicate path IDs detected"
        )

        let deduped = DirectoryTreeLogic.deduplicatedByStableID([docs, file, docsDup, pics])
        expect(deduped.count == 3, "dedupe keeps first of duplicate path")
        expect(deduped[0].name == "Docs", "first Docs kept")
        expect(deduped[1].name == "readme.txt", "file kept")
        expect(deduped[2].name == "Pics", "Pics kept")
        expect(DirectoryTreeLogic.hasUniqueStableIDs(deduped), "deduped list unique")
    }

    static func testDirectoryTreeChildrenFiltering() {
        let visibleDir = treeNode(
            path: "/tmp/tree/Visible",
            name: "Visible",
            isDirectory: true,
            isHidden: false
        )
        let hiddenDir = treeNode(
            path: "/tmp/tree/.Hidden",
            name: ".Hidden",
            isDirectory: true,
            isHidden: true
        )
        let file = treeNode(path: "/tmp/tree/file.txt", name: "file.txt", isDirectory: false)

        let all = DirectoryTreeLogic.directoryChildren(
            from: [visibleDir, hiddenDir, file],
            hideHidden: false
        )
        expect(all.count == 2, "directories only when showing hidden")
        expect(all.map(\.name).sorted() == [".Hidden", "Visible"], "both dirs")

        let filtered = DirectoryTreeLogic.directoryChildren(
            from: [visibleDir, hiddenDir, file],
            hideHidden: true
        )
        expect(filtered.count == 1, "hidden dirs excluded")
        expect(filtered[0].name == "Visible", "only visible dir")
    }

    static func testDirectoryTreeChildrenUpdateBehavior() {
        let a = treeNode(path: "/tmp/tree/A", name: "A", isDirectory: true)
        let b = treeNode(path: "/tmp/tree/B", name: "B", isDirectory: true)
        let aDup = treeNode(path: "/tmp/tree/A/", name: "A", isDirectory: true)

        let first = DirectoryTreeLogic.updatedChildren(previous: nil, incoming: [a, b, aDup])
        expect(first.count == 2, "initial load dedupes")
        expect(DirectoryTreeLogic.hasUniqueStableIDs(first), "initial unique")

        let sameRef = DirectoryTreeLogic.updatedChildren(previous: first, incoming: [a, b])
        expect(sameRef.map(\.id) == first.map(\.id), "equal reload keeps identity sequence")
        expect(sameRef == first, "identical snapshot reuses previous value")

        let aNewer = treeNode(path: "/tmp/tree/A", name: "A", isDirectory: true, size: 42)
        let refreshed = DirectoryTreeLogic.updatedChildren(previous: first, incoming: [aNewer, b])
        expect(refreshed[0].size == 42, "metadata change replaces children")
        expect(refreshed[0].id == a.id, "stable ID preserved across metadata refresh")

        let empty = DirectoryTreeLogic.updatedChildren(previous: first, incoming: [])
        expect(empty.isEmpty, "completed empty load is [] not nil semantics")
    }

    static func testDirectoryTreeExpansionBookkeeping() {
        let home = URL(fileURLWithPath: "/Users/demo")
        var expanded = Set<URL>()

        let expand = DirectoryTreeLogic.applyingExpansion(expanded, url: home, expanded: true)
        expect(expand.didChange, "first expand changes set")
        expect(expand.shouldLoadChildren, "first expand should load children")
        expect(expand.expanded.contains(home.standardizedFileURL), "home expanded")
        expanded = expand.expanded

        let expandAgain = DirectoryTreeLogic.applyingExpansion(expanded, url: home, expanded: true)
        expect(!expandAgain.didChange, "idempotent expand")
        expect(!expandAgain.shouldLoadChildren, "no reload on re-expand")

        let docs = URL(fileURLWithPath: "/Users/demo/Documents")
        let expandDocs = DirectoryTreeLogic.applyingExpansion(expanded, url: docs, expanded: true)
        expanded = expandDocs.expanded

        let collapseHome = DirectoryTreeLogic.applyingExpansion(expanded, url: home, expanded: false)
        expect(collapseHome.didChange, "collapse changes set")
        expect(!collapseHome.shouldLoadChildren, "collapse does not load children")
        expect(!collapseHome.expanded.contains(home.standardizedFileURL), "home collapsed")
        expect(
            collapseHome.expanded.contains(docs.standardizedFileURL),
            "collapse does not clear descendant expansion bookkeeping"
        )
    }

    static func testDirectoryTreeRootSelection() {
        let home = URL(fileURLWithPath: "/Users/demo")
        let docs = URL(fileURLWithPath: "/Users/demo/Documents")
        let apps = URL(fileURLWithPath: "/Applications")
        let root = URL(fileURLWithPath: "/")

        expect(
            DirectoryTreeLogic.treeRoot(current: home, home: home) == home.standardizedFileURL,
            "at Home → Home root"
        )
        expect(
            DirectoryTreeLogic.treeRoot(current: docs, home: home) == home.standardizedFileURL,
            "under Home → Home root"
        )
        expect(
            DirectoryTreeLogic.treeRoot(current: apps, home: home) == root,
            "outside Home → /"
        )
        expect(
            DirectoryTreeLogic.treeRoot(current: root, home: home) == root,
            "at / → /"
        )

        let sibling = URL(fileURLWithPath: "/Users/demo2")
        expect(
            DirectoryTreeLogic.treeRoot(current: sibling, home: home) == root,
            "/Users/demo2 is not under /Users/demo"
        )
    }

    static func testDirectoryTreeAncestorCheck() {
        let home = URL(fileURLWithPath: "/Users/demo")
        let docs = URL(fileURLWithPath: "/Users/demo/Documents")
        let other = URL(fileURLWithPath: "/Users/demo2/Documents")

        expect(DirectoryTreeLogic.isAncestor(home, of: docs), "home ancestors docs")
        expect(!DirectoryTreeLogic.isAncestor(home, of: other), "no false prefix match")
        expect(DirectoryTreeLogic.isAncestor(URL(fileURLWithPath: "/"), of: home), "/ ancestors all")
        expect(!DirectoryTreeLogic.isAncestor(URL(fileURLWithPath: "/"), of: URL(fileURLWithPath: "/")),
               "/ is not ancestor of itself")
    }

    static func testDirectoryTreeDepthIndent() {
        expect(DirectoryTreeLogic.baseIndentPerLevel == 14, "base indent is 14pt")
        expect(DirectoryTreeLogic.leadingIndent(depth: 0, zoom: 1.0) == 0, "root depth → 0")
        expect(DirectoryTreeLogic.leadingIndent(depth: 1, zoom: 1.0) == 14, "depth 1 at 100%")
        expect(DirectoryTreeLogic.leadingIndent(depth: 2, zoom: 1.0) == 28, "depth 2 at 100%")
        expect(DirectoryTreeLogic.leadingIndent(depth: 3, zoom: 1.0) == 42, "depth 3 at 100%")
        expect(DirectoryTreeLogic.leadingIndent(depth: -1, zoom: 1.0) == 0, "negative depth clamps")

        expect(
            DirectoryTreeLogic.leadingIndent(depth: 1, zoom: 2.0) == 28,
            "indent scales with 200% zoom"
        )
        expect(
            DirectoryTreeLogic.leadingIndent(depth: 2, zoom: 0.75) == 21,
            "indent scales with 75% zoom"
        )
        expect(
            DirectoryTreeLogic.nestedChildIndent(zoom: 1.0) == 14,
            "nested child step matches depth-1 indent"
        )
        expect(
            DirectoryTreeLogic.nestedChildIndent(zoom: 1.5) == 21,
            "nested child step scales at 150%"
        )

        let metrics = ZoomLogic.TreeMetrics.at(1.0)
        expect(metrics.indentPerLevel == 14, "TreeMetrics indent at 100%")
        expect(metrics.rowVerticalPadding == 1, "compact row vertical padding")
        let metricsZoom = ZoomLogic.TreeMetrics.at(2.0)
        expect(metricsZoom.indentPerLevel == 28, "TreeMetrics indent at 200%")
        expect(metricsZoom.rowVerticalPadding == 2, "row padding scales with zoom")
    }
}
