import Foundation

public struct WinPEOptionalComponentDependencyResolver: Sendable {
    private let catalog: WinPEOptionalComponentCatalog

    public init(catalog: WinPEOptionalComponentCatalog = .microsoftADK) {
        self.catalog = catalog
    }

    /// Returns a deterministic dependency-first installation order.
    public func resolve(
        requested: Set<WinPEOptionalComponentID>
    ) throws -> [WinPEOptionalComponentDescriptor] {
        enum VisitState { case visiting, visited }
        var states: [WinPEOptionalComponentID: VisitState] = [:]
        var stack: [WinPEOptionalComponentID] = []
        var result: [WinPEOptionalComponentDescriptor] = []

        func visit(_ id: WinPEOptionalComponentID) throws {
            if states[id] == .visited { return }
            if states[id] == .visiting {
                let cycleStart = stack.firstIndex(of: id) ?? stack.startIndex
                throw WinPEOptionalComponentError.dependencyCycle(
                    (Array(stack[cycleStart...]) + [id]).map(\.rawValue)
                )
            }
            states[id] = .visiting
            stack.append(id)
            let descriptor = try catalog.descriptor(for: id)
            for dependency in descriptor.dependencies.sorted() {
                try visit(dependency)
            }
            _ = stack.popLast()
            states[id] = .visited
            result.append(descriptor)
        }

        for id in requested.sorted() {
            try visit(id)
        }
        return result
    }
}
