import XCTest
@testable import Israela

final class AuthValidationTests: XCTestCase {

    // MARK: - Email

    func testValidEmails() {
        XCTAssertTrue(AuthValidation.isValidEmail("test@gmail.com"))
        XCTAssertTrue(AuthValidation.isValidEmail("user.name@domain.co.il"))
        XCTAssertTrue(AuthValidation.isValidEmail("  Test@Example.COM  "))
    }

    func testInvalidEmails() {
        XCTAssertFalse(AuthValidation.isValidEmail("bad@"))
        XCTAssertFalse(AuthValidation.isValidEmail("@bad.com"))
        XCTAssertFalse(AuthValidation.isValidEmail("no-at.com"))
        XCTAssertFalse(AuthValidation.isValidEmail(""))
        XCTAssertFalse(AuthValidation.isValidEmail(String(repeating: "a", count: 255)))
    }

    // MARK: - Israeli mobile

    func testValidIsraeliMobile() {
        XCTAssertTrue(AuthValidation.isValidIsraeliMobile("0501234567"))
        XCTAssertTrue(AuthValidation.isValidIsraeliMobile("05-012-345-67"))
    }

    func testInvalidIsraeliMobile() {
        XCTAssertFalse(AuthValidation.isValidIsraeliMobile("0401234567"))
        XCTAssertFalse(AuthValidation.isValidIsraeliMobile("050123456"))
        XCTAssertFalse(AuthValidation.isValidIsraeliMobile("05012345678"))
        XCTAssertFalse(AuthValidation.isValidIsraeliMobile(""))
    }

    // MARK: - Verification codes

    func testSixDigitCode() {
        XCTAssertTrue(AuthValidation.isValidSixDigitVerificationCode("123456"))
        XCTAssertTrue(AuthValidation.isValidSixDigitVerificationCode("12-34-56"))
        XCTAssertFalse(AuthValidation.isValidSixDigitVerificationCode("12345"))
        XCTAssertFalse(AuthValidation.isValidSixDigitVerificationCode("1234567"))
        XCTAssertEqual(AuthValidation.normalizedSixDigitCode("12a34b56c"), "123456")
        XCTAssertEqual(AuthValidation.normalizedSixDigitCode("1234567890"), "123456")
    }

    func testGenericVerificationCodeLength() {
        XCTAssertTrue(AuthValidation.isValidVerificationCode("1234"))
        XCTAssertTrue(AuthValidation.isValidVerificationCode("12345678"))
        XCTAssertFalse(AuthValidation.isValidVerificationCode("123"))
        XCTAssertFalse(AuthValidation.isValidVerificationCode("123456789"))
    }

    // MARK: - E.164 (aligned with scripts/validate-auth.sh)

    func testIsraeliPhoneToE164() {
        XCTAssertEqual(AuthValidation.israeliPhoneToE164("0508989899"), "+972508989899")
        XCTAssertEqual(AuthValidation.israeliPhoneToE164("508989899"), "+972508989899")
        XCTAssertEqual(AuthValidation.israeliPhoneToE164("972508989899"), "+972508989899")
    }
}
