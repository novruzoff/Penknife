import Foundation
import Testing
@testable import QRStudio

// MARK: - Wi-Fi encoding

@Test(arguments: [
    (
        QRPayload.wifi(ssid: "Home", password: "secret", security: .wpa, hidden: false),
        "WIFI:T:WPA;S:Home;P:secret;H:false;;"
    ),
    (
        .wifi(ssid: #"Caf;e, "A":B\C"#, password: #"p;a,s:s"w\d"#, security: .wpa, hidden: false),
        #"WIFI:T:WPA;S:Caf\;e\, \"A\"\:B\\C;P:p\;a\,s\:s\"w\\d;H:false;;"#
    ),
    (
        .wifi(ssid: "Guest", password: nil, security: .none, hidden: false),
        "WIFI:T:nopass;S:Guest;H:false;;"
    ),
    (
        .wifi(ssid: "Lab", password: "0123456789", security: .wep, hidden: true),
        "WIFI:T:WEP;S:Lab;P:0123456789;H:true;;"
    ),
])
func wifiEncoding(payload: QRPayload, expected: String) {
    #expect(payload.encodedString == expected)
}

// MARK: - vCard encoding

@Test func vCardEncodingEscapesSpecialCharacters() {
    let payload = QRPayload.contact(
        name: "Appleseed, Jane; PhD",
        phone: "+1 555 0100",
        email: "jane@example.com",
        organization: "Example\\Co\nResearch"
    )
    let lines = payload.encodedString.components(separatedBy: "\r\n")
    #expect(lines == [
        "BEGIN:VCARD",
        "VERSION:3.0",
        #"N:;Appleseed\, Jane\; PhD;;;"#,
        #"FN:Appleseed\, Jane\; PhD"#,
        #"ORG:Example\\Co\nResearch"#,
        "TEL:+1 555 0100",
        "EMAIL:jane@example.com",
        "END:VCARD",
    ])
}

@Test func vCardEncodingLeavesOutMissingFields() {
    let payload = QRPayload.contact(name: "Jane", phone: nil, email: nil, organization: nil)
    #expect(payload.encodedString == "BEGIN:VCARD\r\nVERSION:3.0\r\nN:;Jane;;;\r\nFN:Jane\r\nEND:VCARD")
}

// MARK: - Parsing

/// One payload of every case, including escaping edge cases.
let samplePayloads: [QRPayload] = [
    .url(URL(string: "https://www.example.com/article?id=42&utm_source=news#top")!),
    .url(URL(string: "http://example.com")!),
    .text("Hello, world!"),
    .text("Line one\nLine two; with: punctuation"),
    .wifi(ssid: "Home", password: "secret", security: .wpa, hidden: false),
    .wifi(ssid: #"Caf;e, "A":B\C"#, password: #"p;a,s:s"w\d"#, security: .wep, hidden: true),
    .wifi(ssid: "Guest", password: nil, security: .none, hidden: false),
    .wifi(ssid: "Empty Password", password: "", security: .wpa, hidden: false),
    .contact(name: "Jane Appleseed", phone: "+1 555 0100", email: "jane@example.com", organization: "Example Inc."),
    .contact(name: "Appleseed, Jane; PhD", phone: nil, email: nil, organization: "Example\\Co\nResearch"),
    .contact(name: "Solo", phone: nil, email: nil, organization: nil),
]

@Test(arguments: samplePayloads)
func parseRoundTrips(payload: QRPayload) {
    #expect(QRPayload.parse(payload.encodedString) == payload)
}

@Test(arguments: [
    "Just some text",
    "ftp://example.com/file.txt",
    "mailto:jane@example.com",
    "example.com",
    "https://",
    " https://example.com",
    "https://example.com and more",
    "WIFI:T:WPA;P:no-ssid;;",
    "BEGIN:VCARD\r\nVERSION:3.0\r\nFN:Unterminated",
    "",
])
func nonMatchingStringsParseAsText(string: String) {
    #expect(QRPayload.parse(string) == .text(string))
}

@Test func parseAcceptsCommonVariants() {
    #expect(
        QRPayload.parse("wifi:S:Net;T:WPA2;P:pw;;")
            == .wifi(ssid: "Net", password: "pw", security: .wpa, hidden: false)
    )
    #expect(
        QRPayload.parse("BEGIN:VCARD\nVERSION:3.0\nFN:Jane\nTEL;TYPE=CELL:+1 555\nEND:VCARD")
            == .contact(name: "Jane", phone: "+1 555", email: nil, organization: nil)
    )
}
