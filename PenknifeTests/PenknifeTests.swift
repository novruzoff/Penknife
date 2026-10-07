//
//  PenknifeTests.swift
//  PenknifeTests
//
//  Created by novruzoff on 2026-10-05.
//

import Foundation
import Testing
import PenknifeCore
@testable import Penknife

struct PenknifeTests {

    @Test func example() async throws {
        // Write your test here and use APIs like `#expect(...)` to check expected conditions.
        // Swift Testing Documentation
        // https://developer.apple.com/documentation/testing
    }

    /// Verifies the App Group entitlement works at runtime on the
    /// simulator by writing a value through ``SettingsStore``, reading it
    /// back, and resetting it.
    @Test func appGroupSettingsRoundTrip() throws {
        let containerURL = try AppGroup.containerURL()
        #expect(containerURL.isFileURL)

        let store = try SettingsStore.appGroup()
        let key = SettingKey<String>(
            "penknife.test.appgroup.\(UUID().uuidString)",
            default: "missing"
        )
        #expect(store.value(for: key) == "missing")

        store.set("present", for: key)
        #expect(store.value(for: key) == "present")

        store.reset(key)
        #expect(store.value(for: key) == "missing")
    }
}
