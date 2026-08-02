import Foundation
import PXECore

extension PXECore.ImageRemovalTarget {
    var managedImageLocationID: UUID? {
        guard case .managedImageLocation(let id) = self else { return nil }
        return id
    }
}

extension PXECore.ResolvedImageRemovalTarget {
    var managedImageLocationID: UUID? {
        guard case .managedImageLocation(let id) = target else { return nil }
        return id
    }
}
