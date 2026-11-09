@testable import PenknifeAppIntents
import AppIntents
import Foundation
import ImageIO
import PenknifeIntents
import Testing
@testable import PhotoPrivacy

@Test func theRemoveLocationIntentReturnsCopiesWithoutGPS() async throws {
    try await withTemporaryDirectory { directory in
        let photo = try Fixture.write(.jpeg, named: "Trip", in: directory)
        #expect(Fixture.properties(of: photo)[kCGImagePropertyGPSDictionary] != nil)
        let files = try await IntentEnvironment.$workParent.withValue(directory.appending(path: "Work")) {
            try await RemovePhotoLocationIntent(photos: [IntentFile(fileURL: photo, filename: "Trip.jpg")]).perform().value
        }
        let output = try #require(files?.first?.fileURL)
        #expect(Fixture.properties(of: output)[kCGImagePropertyGPSDictionary] == nil)
        // The original is untouched.
        #expect(Fixture.properties(of: photo)[kCGImagePropertyGPSDictionary] != nil)
    }
}
