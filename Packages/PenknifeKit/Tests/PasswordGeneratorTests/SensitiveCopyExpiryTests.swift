import Foundation
import Testing
import UIKit
@testable import PasswordGenerator
@testable import PenknifeUI

// The sensitive copy expiry has one source, Pasteboard.sensitiveCopyExpiry,
// and the Password Generator footer is built from it.

@Test func sensitiveCopyExpiryIsUnchanged() {
    // Behaviour for every caller stays exactly as before: 60 seconds.
    #expect(Pasteboard.sensitiveCopyExpiry == 60)
}

/// The default options, which copySensitive passes its own default into,
/// expire exactly sensitiveCopyExpiry seconds after the copy and are
/// local-only.
@Test func defaultSensitiveOptionsExpireAfterTheConstant() throws {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let options = Pasteboard.sensitiveOptions(now: now)
    let expiration = try #require(options[.expirationDate] as? Date)
    #expect(expiration == now.addingTimeInterval(Pasteboard.sensitiveCopyExpiry))
    #expect(options[.localOnly] as? Bool == true)
}

private let english = Locale(identifier: "en_US")

@Test func footerStatesTheExpiryFromTheConstant() {
    let expected = Duration.seconds(Pasteboard.sensitiveCopyExpiry)
        .formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide).locale(english))
    #expect(expected == "1 minute")

    #expect(PasswordGeneratorView.copyFooter(for: .password, locale: english)
        == "Copied passwords stay on this iPhone, are not shared through Universal Clipboard, and are removed from the clipboard after 1 minute.")
    #expect(PasswordGeneratorView.copyFooter(for: .passphrase, locale: english)
        == "Copied passphrases stay on this iPhone, are not shared through Universal Clipboard, and are removed from the clipboard after 1 minute.")
}

/// Another expiry changes the text, so no number is hard-coded in it.
@Test(arguments: [(90.0, "1 minute, 30 seconds"), (120.0, "2 minutes"), (45.0, "45 seconds")])
func footerFollowsTheExpiryValue(expiry: TimeInterval, phrase: String) {
    let footer = PasswordGeneratorView.copyFooter(for: .password, expiry: expiry, locale: english)
    #expect(footer.hasSuffix("after \(phrase)."))
}

/// The duration is formatted for the locale.
@Test func footerDurationIsLocalized() {
    let german = Locale(identifier: "de_DE")
    let footer = PasswordGeneratorView.copyFooter(for: .password, locale: german)
    let duration = Duration.seconds(Pasteboard.sensitiveCopyExpiry)
        .formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide).locale(german))
    #expect(footer.contains(duration))
    #expect(!footer.contains("1 minute"))
}
