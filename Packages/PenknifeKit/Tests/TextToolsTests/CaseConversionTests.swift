import Testing
@testable import TextTools

struct CaseCase: CustomTestStringConvertible, Sendable {
    let input: String
    let textCase: TextCase
    let expected: String
    var testDescription: String { "\(input.debugDescription) to \(textCase)" }

    static func all(_ input: String, _ expected: [TextCase: String]) -> [CaseCase] {
        expected.sorted { $0.key.rawValue < $1.key.rawValue }
            .map { CaseCase(input: input, textCase: $0.key, expected: $0.value) }
    }

    static let helloWorld = all("hello world", [
        .upper: "HELLO WORLD",
        .lower: "hello world",
        .title: "Hello World",
        .sentence: "Hello world",
        .camel: "helloWorld",
        .pascal: "HelloWorld",
        .snake: "hello_world",
        .kebab: "hello-world",
        .constant: "HELLO_WORLD",
    ])

    static let identifiers: [CaseCase] =
        all("userID", [
            .camel: "userId", .pascal: "UserId", .snake: "user_id",
            .kebab: "user-id", .constant: "USER_ID",
        ])
        + all("parseHTTPResponse", [
            .camel: "parseHttpResponse", .pascal: "ParseHttpResponse",
            .snake: "parse_http_response", .kebab: "parse-http-response",
            .constant: "PARSE_HTTP_RESPONSE",
        ])
        + all("already_snake_case", [
            .camel: "alreadySnakeCase", .pascal: "AlreadySnakeCase",
            .snake: "already_snake_case", .kebab: "already-snake-case",
            .constant: "ALREADY_SNAKE_CASE",
        ])
        + all("kebab-case-input", [
            .camel: "kebabCaseInput", .pascal: "KebabCaseInput",
            .snake: "kebab_case_input", .kebab: "kebab-case-input",
            .constant: "KEBAB_CASE_INPUT",
        ])
        + all("Version 2 release", [
            .camel: "version2Release", .pascal: "Version2Release",
            .snake: "version_2_release", .kebab: "version-2-release",
            .constant: "VERSION_2_RELEASE",
        ])
        + all("  Hello, world! (again)  ", [
            .camel: "helloWorldAgain", .snake: "hello_world_again",
        ])

    static let spacingPreserved: [CaseCase] = [
        CaseCase(input: "Line one\n  line Two\n", textCase: .upper, expected: "LINE ONE\n  LINE TWO\n"),
        CaseCase(input: "Line ONE\n\n  LINE two", textCase: .lower, expected: "line one\n\n  line two"),
        CaseCase(input: "hello  wORLD\nsecond line", textCase: .title, expected: "Hello  World\nSecond Line"),
        CaseCase(input: "don't stop", textCase: .title, expected: "Don't Stop"),
        CaseCase(
            input: "hello WORLD. this Is it!  yes\nno",
            textCase: .sentence,
            expected: "Hello WORLD. This is it!  Yes\nno"
        ),
        CaseCase(input: "pi is 3.14 today", textCase: .sentence, expected: "Pi is 3.14 today"),
    ]

    static let acronyms: [CaseCase] = [
        CaseCase(input: "NASA launch", textCase: .title, expected: "NASA Launch"),
        CaseCase(input: "the HTTP API", textCase: .title, expected: "The HTTP API"),
        CaseCase(input: "my user ID card", textCase: .title, expected: "My User ID Card"),
        CaseCase(input: "A big day", textCase: .title, expected: "A Big Day"),
        CaseCase(input: "WE watched the NASA launch.", textCase: .sentence, expected: "WE watched the NASA launch."),
        CaseCase(input: "NASA launched. It WORKED", textCase: .sentence, expected: "NASA launched. It WORKED"),
        CaseCase(input: "I said HELLO there", textCase: .sentence, expected: "I said HELLO there"),
        CaseCase(input: "a Mixed Case Title", textCase: .sentence, expected: "A mixed case title"),
    ]
}

@Test(arguments: CaseCase.helloWorld)
func convertsHelloWorldToEveryCase(_ testCase: CaseCase) {
    #expect(CaseConversion.convert(testCase.input, to: testCase.textCase) == testCase.expected)
}

@Test(arguments: CaseCase.identifiers)
func identifierCasesSplitWordsCorrectly(_ testCase: CaseCase) {
    #expect(CaseConversion.convert(testCase.input, to: testCase.textCase) == testCase.expected)
}

@Test(arguments: CaseCase.spacingPreserved)
func letterCasesPreserveSpacingAndLines(_ testCase: CaseCase) {
    #expect(CaseConversion.convert(testCase.input, to: testCase.textCase) == testCase.expected)
}

@Test(arguments: CaseCase.acronyms)
func titleAndSentenceCaseKeepAcronyms(_ testCase: CaseCase) {
    #expect(CaseConversion.convert(testCase.input, to: testCase.textCase) == testCase.expected)
}

@Test(arguments: [
    ("userID", ["user", "ID"]),
    ("parseHTTPResponse", ["parse", "HTTP", "Response"]),
    ("md5Hash", ["md5", "Hash"]),
    ("utf8", ["utf8"]),
    ("don't stop", ["dont", "stop"]),
    ("__private--name__", ["private", "name"]),
    ("", []),
])
func wordSplitting(input: String, expected: [String]) {
    #expect(CaseConversion.words(in: input) == expected)
}
