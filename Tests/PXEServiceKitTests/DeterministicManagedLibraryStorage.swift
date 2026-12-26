import Foundation
@testable import PXEServiceKit

/// Capacity is a fixture dependency; filesystem authority and the production
/// 10 GiB reserve remain real and unchanged in the exercised library.
struct DeterministicManagedLibraryStorage {
    static let availableCapacityBytes =
        BootPayloadStorageBudget.defaultMinimumFreeSpaceReserveBytes + 32 * 1_024 * 1_024

    let root: URL
    let budget: BootPayloadStorageBudget

    init(root: URL) throws {
        self.root = root.standardizedFileURL
        self.budget = try BootPayloadStorageBudget(
            capacityRoot: self.root,
            availableCapacity: Self.availableCapacity
        )
    }

    func makeLibrary() throws -> ManagedLibrary {
        try ManagedLibrary(
            root: root,
            mounter: nil,
            availableCapacity: Self.availableCapacity,
            storageBudget: budget
        )
    }

    static func availableCapacity(at _: URL) throws -> Int64? {
        availableCapacityBytes
    }
}
