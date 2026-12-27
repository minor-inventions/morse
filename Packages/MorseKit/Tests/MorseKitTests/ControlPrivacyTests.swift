import ApplicationServices
import Testing

@testable import MorseContext

struct ControlPrivacyTests {
    @Test func labelReadOmitsValue() {
        #expect(!AppControls.labelKeys.contains(kAXValueAttribute))
    }

    @Test func rejectChangedKindBeforeKeepingControlOrWalkingChildren() {
        let role = kAXTextFieldRole
        var values = [kAXRoleAttribute: role as AnyObject]
        #expect(AppControls.matches(.init(values: values), role: role))
        values[kAXSubroleAttribute] = kAXSecureTextFieldSubrole as AnyObject
        values[kAXValueAttribute] = "private" as AnyObject
        #expect(!AppControls.matches(.init(values: values), role: role))
        #expect(!AppControls.matches(.init(values: [:]), role: role))
    }
}
