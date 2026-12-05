import CoreLocation
import XCTest
import PofudukCore
@testable import Pofuduk

final class CoreLocationProviderTests: XCTestCase {
    func testDeniedErrorWhilePermissionIsOnIsAFailedFixNotARefusal() {
        // "Konum izni verilmedi" with the permission on, and no way out, came from exactly this.
        XCTAssertEqual(CoreLocationProvider.failure(code: .denied, status: .authorizedWhenInUse), .unavailable)
        XCTAssertEqual(CoreLocationProvider.failure(code: .denied, status: .authorizedAlways), .unavailable)
        XCTAssertEqual(CoreLocationProvider.failure(code: .denied, status: .notDetermined), .unavailable)
    }

    func testDeniedErrorWithRefusedPermissionIsARefusal() {
        XCTAssertEqual(CoreLocationProvider.failure(code: .denied, status: .denied), .permissionDenied)
        XCTAssertEqual(CoreLocationProvider.failure(code: .denied, status: .restricted), .permissionDenied)
    }

    func testOtherErrorsAreFailedFixes() {
        XCTAssertEqual(CoreLocationProvider.failure(code: .network, status: .authorizedWhenInUse), .unavailable)
        XCTAssertEqual(CoreLocationProvider.failure(code: nil, status: .denied), .unavailable)
    }
}
