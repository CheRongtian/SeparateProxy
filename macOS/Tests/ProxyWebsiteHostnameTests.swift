import Foundation
import XCTest
@testable import SeparateProxyCore

final class ProxyWebsiteHostnameTests: XCTestCase {
    func testNormalizesHTTPSURLToExactHostname() throws {
        XCTAssertEqual(
            try ProxyWebsiteHostnameNormalizer.normalize(
                "  https://WWW.Example.COM/path?q=1#fragment  "
            ),
            "www.example.com"
        )
        XCTAssertEqual(
            try ProxyWebsiteHostnameNormalizer.normalize("HTTPS://CHATGPT.COM/"),
            "chatgpt.com"
        )
    }

    func testAcceptsBareHostnameAndRemovesOneTrailingDot() throws {
        XCTAssertEqual(
            try ProxyWebsiteHostnameNormalizer.normalize("Example.COM."),
            "example.com"
        )
    }

    func testConvertsUnicodeHostnameToASCII() throws {
        XCTAssertEqual(
            try ProxyWebsiteHostnameNormalizer.normalize("https://bücher.de/"),
            "xn--bcher-kva.de"
        )
    }

    func testAllowsExplicitHTTPSPortOnly() throws {
        XCTAssertEqual(
            try ProxyWebsiteHostnameNormalizer.normalize("https://example.com:443/path"),
            "example.com"
        )
        XCTAssertThrowsError(
            try ProxyWebsiteHostnameNormalizer.normalize("https://example.com:8443")
        )
    }

    func testRejectsUnsupportedOrAmbiguousInputs() {
        let rejected = [
            "http://example.com",
            "ftp://example.com",
            "https://user:password@example.com",
            "https://*.example.com",
            "https://example..com",
            "example.com..",
            "example .com",
            "https://192.0.2.1",
            "https://[2001:db8::1]",
            "https://example.com:",
            #"example.com\",\"action\":\"route"#,
            "file:///tmp/example.com",
            "javascript:example.com",
        ]
        for input in rejected {
            XCTAssertThrowsError(
                try ProxyWebsiteHostnameNormalizer.normalize(input),
                "Expected rejection for \(input)"
            )
        }
    }

    func testAddingDeduplicatesAndSorts() throws {
        var hostnames = try ProxyWebsiteHostnameNormalizer.adding(
            "https://B.example/path",
            to: ["c.example", "a.example"]
        )
        hostnames = try ProxyWebsiteHostnameNormalizer.adding(
            "b.example",
            to: hostnames
        )
        XCTAssertEqual(hostnames, ["a.example", "b.example", "c.example"])
    }

    func testCustomValidationRequiresCanonicalNormalizedList() throws {
        XCTAssertEqual(
            try ProxyWebsiteHostnameNormalizer.validateCustomNormalizedList([
                "example.com",
                "chatgpt.com",
                "example.com",
            ]),
            ["chatgpt.com", "example.com"]
        )
        for invalid in [
            ["Example.com"],
            ["https://example.com"],
            ["example.com/"],
            ["*.example.com"],
            ["192.0.2.1"],
        ] {
            XCTAssertThrowsError(
                try ProxyWebsiteHostnameNormalizer.validateCustomNormalizedList(invalid)
            )
        }
    }

    func testCustomListRejectsMoreThanOneHundredHostnames() {
        let hostnames = (0...100).map { "host\($0).example" }
        XCTAssertThrowsError(
            try ProxyWebsiteHostnameNormalizer.validateCustomNormalizedList(hostnames)
        ) { error in
            XCTAssertEqual(
                error as? ProxyWebsiteHostnameError,
                .tooManyCustomHostnames
            )
        }
    }

    func testExactHostnameDoesNotImplySubdomains() throws {
        let hostnames = try ProxyWebsiteHostnameNormalizer.validateCustomNormalizedList([
            "chatgpt.com",
        ])
        XCTAssertTrue(hostnames.contains("chatgpt.com"))
        XCTAssertFalse(hostnames.contains("ab.chatgpt.com"))
        XCTAssertFalse(hostnames.contains("evilchatgpt.com"))

        XCTAssertEqual(
            try ProxyWebsiteHostnameNormalizer.adding(
                "https://ab.chatgpt.com/path",
                to: hostnames
            ),
            ["ab.chatgpt.com", "chatgpt.com"]
        )
    }

    func testGoogleWebsiteRoutingContainsExactlyTheFrozenTwentyOneExactHostnames() throws {
        XCTAssertEqual(GoogleWebsiteRouting.hostnames.count, 21)
        XCTAssertEqual(Set(GoogleWebsiteRouting.hostnames), Set([
            "google.com",
            "www.google.com",
            "drive.google.com",
            "docs.google.com",
            "sheets.google.com",
            "slides.google.com",
            "drive.usercontent.google.com",
            "accounts.google.com",
            "gemini.google.com",
            "jnn-pa.googleapis.com",
            "www.googleapis.com",
            "push.clients6.google.com",
            "aistudio.google.com",
            "alkalimakersuite-pa.clients6.google.com",
            "content.googleapis.com",
            "clients6.google.com",
            "apis.google.com",
            "geminiweb-pa.clients6.google.com",
            "www.gstatic.com",
            "gemini.gstatic.com",
            "waa-pa.clients6.google.com",
        ]))
        XCTAssertEqual(
            try ProxyWebsiteHostnameNormalizer.validateEffectiveNormalizedList(
                GoogleWebsiteRouting.hostnames
            ),
            GoogleWebsiteRouting.hostnames.sorted()
        )
        XCTAssertTrue(GoogleWebsiteRouting.hostnames.allSatisfy { hostname in
            !hostname.contains("*") && !hostname.hasPrefix(".")
        })
    }

    func testGoogleWebsiteRoutingDisabledPreservesExistingCustomBehavior() throws {
        XCTAssertEqual(
            try ChromeWebsiteRouting.effectiveHostnames(
                customHostnames: [],
                googleIsEnabled: false,
                chatGPTIsEnabled: false
            ),
            []
        )
        XCTAssertEqual(
            try ChromeWebsiteRouting.effectiveHostnames(
                customHostnames: ["z.example.com", "a.example.com"],
                googleIsEnabled: false,
                chatGPTIsEnabled: false
            ),
            ["a.example.com", "z.example.com"]
        )
        XCTAssertEqual(
            try ChromeWebsiteRouting.effectiveHostnames(
                customHostnames: [],
                googleIsEnabled: true,
                chatGPTIsEnabled: false
            ),
            GoogleWebsiteRouting.hostnames.sorted()
        )
    }

    func testGoogleWebsiteRoutingMergesDeduplicatesAndDoesNotMutateCustomData() throws {
        let customHostnames = ["z.example.com", "accounts.google.com"]
        let originalCustomHostnames = customHostnames
        let effective = try ChromeWebsiteRouting.effectiveHostnames(
            customHostnames: customHostnames,
            googleIsEnabled: true,
            chatGPTIsEnabled: false
        )

        XCTAssertEqual(customHostnames, originalCustomHostnames)
        XCTAssertEqual(effective, Array(Set(
            customHostnames + GoogleWebsiteRouting.hostnames
        )).sorted())
        XCTAssertEqual(effective.filter { $0 == "accounts.google.com" }.count, 1)
    }

    func testGoogleWebsiteRoutingAcceptsOneHundredCustomPlusTwentyOneBuiltIn() throws {
        let customHostnames = (0..<100).map { "host\($0).example" }
        let effective = try ChromeWebsiteRouting.effectiveHostnames(
            customHostnames: customHostnames,
            googleIsEnabled: true,
            chatGPTIsEnabled: false
        )

        XCTAssertEqual(effective.count, 121)
        XCTAssertEqual(
            try ProxyWebsiteHostnameNormalizer.validateEffectiveNormalizedList(effective),
            effective
        )

        let tooManyCustomHostnames = (0..<101).map { "custom\($0).example" }
        XCTAssertThrowsError(
            try ChromeWebsiteRouting.effectiveHostnames(
                customHostnames: tooManyCustomHostnames,
                googleIsEnabled: true,
                chatGPTIsEnabled: false
            )
        ) { error in
            XCTAssertEqual(
                error as? ProxyWebsiteHostnameError,
                .tooManyCustomHostnames
            )
        }
    }

    func testEffectiveListAcceptsOneHundredTwentyFiveAndRejectsOneHundredTwentySix() throws {
        let accepted = (0..<125).map { "host\($0).example" }
        XCTAssertEqual(
            try ProxyWebsiteHostnameNormalizer.validateEffectiveNormalizedList(accepted),
            accepted.sorted()
        )

        let rejected = (0..<126).map { "host\($0).example" }
        XCTAssertThrowsError(
            try ProxyWebsiteHostnameNormalizer.validateEffectiveNormalizedList(rejected)
        ) { error in
            XCTAssertEqual(
                error as? ProxyWebsiteHostnameError,
                .tooManyEffectiveHostnames
            )
        }
        XCTAssertThrowsError(
            try ProxyWebsiteHostnameNormalizer.validateEffectiveNormalizedList([
                "*.example.com",
            ])
        )
    }

    func testHostnameVisibilityRequirementCoversGoogleAndCustomCombinations() {
        XCTAssertFalse(ChromeWebsiteRouting.requiresHostnameVisibility(
            chromeIsSelected: true,
            customHostnames: [],
            googleIsEnabled: false,
            chatGPTIsEnabled: false
        ))
        XCTAssertTrue(ChromeWebsiteRouting.requiresHostnameVisibility(
            chromeIsSelected: true,
            customHostnames: ["example.com"],
            googleIsEnabled: false,
            chatGPTIsEnabled: false
        ))
        XCTAssertTrue(ChromeWebsiteRouting.requiresHostnameVisibility(
            chromeIsSelected: true,
            customHostnames: [],
            googleIsEnabled: true,
            chatGPTIsEnabled: false
        ))
        XCTAssertTrue(ChromeWebsiteRouting.requiresHostnameVisibility(
            chromeIsSelected: true,
            customHostnames: ["example.com"],
            googleIsEnabled: true,
            chatGPTIsEnabled: false
        ))
        XCTAssertFalse(ChromeWebsiteRouting.requiresHostnameVisibility(
            chromeIsSelected: false,
            customHostnames: ["example.com"],
            googleIsEnabled: true,
            chatGPTIsEnabled: false
        ))
    }

    func testChatGPTWebsiteRoutingContainsExactlyFourExactHostnames() throws {
        XCTAssertEqual(ChatGPTWebsiteRouting.hostnames, [
            "chatgpt.com",
            "ws.chatgpt.com",
            "cdn.platform.openai.com",
            "files.oaiusercontent.com",
        ])
        XCTAssertEqual(
            try ProxyWebsiteHostnameNormalizer.validateEffectiveNormalizedList(
                ChatGPTWebsiteRouting.hostnames
            ),
            ChatGPTWebsiteRouting.hostnames.sorted()
        )
    }

    func testChromeWebsiteRoutingCoversAllBuiltInSwitchCombinations() throws {
        let customHostnames = ["custom.example"]
        XCTAssertEqual(
            try ChromeWebsiteRouting.effectiveHostnames(
                customHostnames: customHostnames,
                googleIsEnabled: false,
                chatGPTIsEnabled: false
            ),
            customHostnames
        )
        XCTAssertEqual(
            try ChromeWebsiteRouting.effectiveHostnames(
                customHostnames: customHostnames,
                googleIsEnabled: true,
                chatGPTIsEnabled: false
            ),
            Array(Set(customHostnames + GoogleWebsiteRouting.hostnames)).sorted()
        )
        XCTAssertEqual(
            try ChromeWebsiteRouting.effectiveHostnames(
                customHostnames: customHostnames,
                googleIsEnabled: false,
                chatGPTIsEnabled: true
            ),
            Array(Set(customHostnames + ChatGPTWebsiteRouting.hostnames)).sorted()
        )
        XCTAssertEqual(
            try ChromeWebsiteRouting.effectiveHostnames(
                customHostnames: customHostnames,
                googleIsEnabled: true,
                chatGPTIsEnabled: true
            ),
            Array(Set(
                customHostnames
                    + GoogleWebsiteRouting.hostnames
                    + ChatGPTWebsiteRouting.hostnames
            )).sorted()
        )
    }

    func testChatGPTDisabledStillAllowsSameHostnameFromCustomWebsites() throws {
        XCTAssertEqual(
            try ChromeWebsiteRouting.effectiveHostnames(
                customHostnames: ["chatgpt.com"],
                googleIsEnabled: false,
                chatGPTIsEnabled: false
            ),
            ["chatgpt.com"]
        )
    }

    func testBuiltInHostnamesDoNotConsumeCustomQuotaAndEffectiveLimitIsDerived() throws {
        let customHostnames = (0..<100).map { "custom\($0).example" }
        let effective = try ChromeWebsiteRouting.effectiveHostnames(
            customHostnames: customHostnames,
            googleIsEnabled: true,
            chatGPTIsEnabled: true
        )

        XCTAssertEqual(ProxyWebsiteHostnameNormalizer.maximumCustomHostnameCount, 100)
        XCTAssertEqual(
            ProxyWebsiteHostnameNormalizer.maximumEffectiveHostnameCount,
            ProxyWebsiteHostnameNormalizer.maximumCustomHostnameCount
                + GoogleWebsiteRouting.hostnames.count
                + ChatGPTWebsiteRouting.hostnames.count
        )
        XCTAssertEqual(effective.count, 125)
    }

    func testChatGPTSwitchRequiresHostnameVisibilityOnlyWhenChromeIsSelected() {
        XCTAssertTrue(ChromeWebsiteRouting.requiresHostnameVisibility(
            chromeIsSelected: true,
            customHostnames: [],
            googleIsEnabled: false,
            chatGPTIsEnabled: true
        ))
        XCTAssertFalse(ChromeWebsiteRouting.requiresHostnameVisibility(
            chromeIsSelected: false,
            customHostnames: [],
            googleIsEnabled: false,
            chatGPTIsEnabled: true
        ))
    }

    func testChatGPTMigrationEnablesBuiltInRoutingAndPreservesOtherCustomWebsites() {
        let migration = ChatGPTWebsiteRouting.migrateLegacyConfiguration(
            customHostnames: [
                "cdn.platform.openai.com",
                "chatgpt.com",
                "github.com",
                "sto9.com",
                "ws.chatgpt.com",
                "www.acgxmh.com",
                "www.wmanhua.com",
            ],
            isEnabled: false,
            migrationCompleted: false
        )

        XCTAssertTrue(migration.isEnabled)
        XCTAssertEqual(migration.customHostnames, [
            "github.com",
            "sto9.com",
            "www.acgxmh.com",
            "www.wmanhua.com",
        ])
    }

    func testChatGPTMigrationPreservesFileServiceCustomHostname() {
        let migration = ChatGPTWebsiteRouting.migrateLegacyConfiguration(
            customHostnames: ["chatgpt.com", "files.oaiusercontent.com"],
            isEnabled: false,
            migrationCompleted: false
        )
        XCTAssertTrue(migration.isEnabled)
        XCTAssertEqual(migration.customHostnames, ["files.oaiusercontent.com"])
    }

    func testChatGPTMigrationRecoversAfterHostCleanupBeforeMarkerWrite() {
        let migration = ChatGPTWebsiteRouting.migrateLegacyConfiguration(
            customHostnames: ["github.com"],
            isEnabled: true,
            migrationCompleted: false
        )

        XCTAssertTrue(migration.isEnabled)
        XCTAssertEqual(migration.customHostnames, ["github.com"])
    }

    func testChatGPTMigrationIsIdempotentAfterCompletion() {
        let first = ChatGPTWebsiteRouting.migrateLegacyConfiguration(
            customHostnames: ["chatgpt.com", "github.com"],
            isEnabled: false,
            migrationCompleted: false
        )
        let second = ChatGPTWebsiteRouting.migrateLegacyConfiguration(
            customHostnames: first.customHostnames,
            isEnabled: first.isEnabled,
            migrationCompleted: true
        )

        XCTAssertEqual(second, first)
    }

    func testChatGPTMigrationDoesNotEnableUsersWithoutLegacyChatGPTConfiguration() {
        let migration = ChatGPTWebsiteRouting.migrateLegacyConfiguration(
            customHostnames: ["github.com"],
            isEnabled: false,
            migrationCompleted: false
        )

        XCTAssertFalse(migration.isEnabled)
        XCTAssertEqual(migration.customHostnames, ["github.com"])
    }

    func testChatGPTMigrationRequiresExactLegacyTriggerHostname() {
        let migration = ChatGPTWebsiteRouting.migrateLegacyConfiguration(
            customHostnames: ["cdn.platform.openai.com", "ws.chatgpt.com"],
            isEnabled: false,
            migrationCompleted: false
        )

        XCTAssertFalse(migration.isEnabled)
        XCTAssertEqual(
            migration.customHostnames,
            ["cdn.platform.openai.com", "ws.chatgpt.com"]
        )
    }

    func testCompletedChatGPTMigrationDoesNotOverrideLaterManualChoices() {
        let migration = ChatGPTWebsiteRouting.migrateLegacyConfiguration(
            customHostnames: ["chatgpt.com", "github.com"],
            isEnabled: false,
            migrationCompleted: true
        )

        XCTAssertFalse(migration.isEnabled)
        XCTAssertEqual(migration.customHostnames, ["chatgpt.com", "github.com"])
    }
}
