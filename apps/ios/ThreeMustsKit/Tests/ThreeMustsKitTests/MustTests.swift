import Testing
@testable import ThreeMustsKit

@Test("Must and Block cases match backend contract")
func enumRawValuesMatchContract() {
    #expect(Must.allCases.map(\.rawValue) == ["stretch", "meditate", "move"])
    #expect(Block.allCases.map(\.rawValue) == ["legs", "core", "upper"])
}
