import Foundation
import Testing

@testable import VoltTools

/// RFC 6238 appendix B. Each algorithm has its own seed length in the reference code.
private let seeds: [TOTP.Algorithm: String] = [
    .sha1: "12345678901234567890",
    .sha256: "12345678901234567890123456789012",
    .sha512: "1234567890123456789012345678901234567890123456789012345678901234",
]

private let times: [TimeInterval] = [
    59, 1_111_111_109, 1_111_111_111, 1_234_567_890, 2_000_000_000, 20_000_000_000,
]

private let expected: [TOTP.Algorithm: [String]] = [
    .sha1: ["94287082", "07081804", "14050471", "89005924", "69279037", "65353130"],
    .sha256: ["46119246", "68084774", "67062674", "91819424", "90698825", "77737706"],
    .sha512: ["90693936", "25091201", "99943326", "93441116", "38618901", "47863826"],
]

@Test(arguments: [TOTP.Algorithm.sha1, .sha256, .sha512])
func matchesTheRFCVectors(algorithm: TOTP.Algorithm) throws {
    let seed = try #require(seeds[algorithm])
    let totp = try #require(TOTP(secret: Data(seed.utf8), algorithm: algorithm, digits: 8))
    #expect(times.map { totp.code(at: Date(timeIntervalSince1970: $0)) } == expected[algorithm])
}

/// Base32 of the 20-byte SHA1 seed.
private let base32 = "GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ"

@Test func readsABareSecretHoweverItIsWritten() throws {
    let plain = try #require(TOTP(base32))
    for text in [
        base32.lowercased(), "GEZD GNBV-GY3T QOJQ GEZD GNBV GY3T QOJQ ====", " \(base32)\n",
    ] {
        #expect(TOTP(text) == plain)
    }
    #expect(plain.code(at: Date(timeIntervalSince1970: 59)) == "287082")
}

@Test func readsAnOtpauthURI() throws {
    let totp = try #require(
        TOTP(
            "otpauth://totp/Ex%20ample:alice@example.com?secret=\(base32)&issuer=Ex"
                + "&algorithm=sha256&digits=8&period=60"))
    #expect(totp.algorithm == .sha256)
    #expect(totp.digits == 8)
    #expect(totp.period == 60)
    #expect(TOTP("otpauth://totp/a?secret=\(base32)") == TOTP(base32))
}

@Test(arguments: [
    "", "   ", "not base32 !", "1890", "A", "====",
    "otpauth://hotp/a?secret=GEZDGNBV&counter=1",
    "otpauth://totp/a",
    "otpauth://totp/a?secret=",
    "otpauth://totp/a?secret=GEZDGNBV&digits=0",
    "otpauth://totp/a?secret=GEZDGNBV&digits=99",
    "otpauth://totp/a?secret=GEZDGNBV&period=0",
    "otpauth://totp/a?secret=GEZDGNBV&period=-30",
    "otpauth://totp/a?secret=GEZDGNBV&algorithm=MD5",
    "steam://GEZDGNBV",
    "https://totp/a?secret=GEZDGNBV",
])
func refusesWhatItCannotRead(setup: String) {
    #expect(TOTP(setup) == nil)
}

@Test func countsDownWithinThePeriod() throws {
    let totp = try #require(TOTP(base32))
    #expect(totp.secondsRemaining(at: Date(timeIntervalSince1970: 0)) == 30)
    #expect(totp.secondsRemaining(at: Date(timeIntervalSince1970: 29.9)) == 1)
    #expect(totp.secondsRemaining(at: Date(timeIntervalSince1970: 30)) == 30)
    #expect("\(totp)" == "<redacted>")
}
