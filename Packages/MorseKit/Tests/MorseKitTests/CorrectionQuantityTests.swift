import Testing

@testable import MorseDictation

@Suite struct CorrectionQuantityTests {
    @Test func earlierQuantitySurvivesDateCorrection() {
        let said = "Ship 7 builds. Meet Tuesday, I meant Wednesday."
        #expect(MeaningGuard.change(from: said, to: "Ship builds. Meet Wednesday.") == .numbers)
        #expect(MeaningGuard.change(from: said, to: "Ship 7 builds. Meet Wednesday.") == nil)
    }

    @Test func earlierRefusalSurvivesDateCorrection() {
        let said = "Do not deploy 7 builds. Meet Tuesday, no, Wednesday."
        #expect(MeaningGuard.change(from: said, to: "Deploy builds. Meet Wednesday.") != nil)
    }

    @Test func directCorrectionCanRemoveTheOldTime() {
        let said = "Ship 7 builds at 3, I meant at 4."
        #expect(MeaningGuard.change(from: said, to: "Ship 7 builds at 4.") == nil)
        #expect(MeaningGuard.change(from: said, to: "Ship builds at 4.") == .numbers)
    }
}
