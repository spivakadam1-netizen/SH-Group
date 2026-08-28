import XCTest
@testable import Israela

/// Client-side QA for auth error routing (registration vs login).
final class RegistrationFlowLogicTests: XCTestCase {

    func testAccountNotFoundSuggestsRegister() {
        let error = UserAccountService.UserAccountError.accountNotFound
        XCTAssertEqual(error.recoveryDestination, .register)
    }

    func testRegistrationIncompleteSuggestsRegister() {
        let error = UserAccountService.UserAccountError.registrationIncomplete
        XCTAssertEqual(error.recoveryDestination, .register)
    }

    func testUserAlreadyRegisteredSuggestsLogin() {
        let error = UserAccountService.UserAccountError.userAlreadyRegistered
        XCTAssertEqual(error.recoveryDestination, .login)
    }

    func testCredentialsMismatchHasNoAutoRecovery() {
        let error = UserAccountService.UserAccountError.credentialsMismatch
        XCTAssertEqual(error.recoveryDestination, .none)
    }

    func testSixDigitCodeFormat() {
        XCTAssertTrue(AuthValidation.isValidSixDigitVerificationCode("123456"))
        XCTAssertTrue(AuthValidation.isValidSixDigitVerificationCode("000001"))
        XCTAssertFalse(AuthValidation.isValidSixDigitVerificationCode("12345"))
        XCTAssertFalse(AuthValidation.isValidSixDigitVerificationCode("1234567"))
    }
}
