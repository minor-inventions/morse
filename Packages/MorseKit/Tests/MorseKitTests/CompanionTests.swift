import SwiftUI
import Testing

@testable import MorseCompanion

@Suite struct CompanionTests {
    @Test func greeting() {
        let timeline = KeyframeTimeline(initialValue: CompanionBeat()) {
            CompanionBeat.greeting()
        }
        let peak = timeline.value(time: 0.22)
        #expect(abs(peak.dot + 7) < 0.001)
        let wink = timeline.value(time: 0.32)
        #expect(abs(wink.wink) < 0.001)
        #expect(wink.tilt < -10)
        #expect(wink.lift < 0)
        let end = timeline.value(time: timeline.duration)
        #expect(abs(end.dot) < 0.001)
        #expect(abs(end.tilt) < 0.001)
        #expect(abs(end.wink - 1) < 0.001)
    }

    @Test func oneDrawingAtEverySize() {
        let reference = CompanionGeometry(height: 18.5, vertical: false)
        #expect(reference.size == CGSize(width: 25, height: 18.5))
        #expect(reference.scale == 1)
        for height: CGFloat in [11, 15, 16, 20, 36] {
            let horizontal = CompanionGeometry(height: height, vertical: false)
            let vertical = CompanionGeometry(height: height, vertical: true)
            #expect(horizontal.size == reference.size)
            #expect(vertical.size.width == reference.size.height)
            #expect(vertical.size.height == reference.size.width)
            #expect(abs(horizontal.size.height * horizontal.scale - height) < 0.001)
            #expect(abs(vertical.size.height * vertical.scale - height) < 0.001)
        }
    }

    @Test func faceMatchesPeakMeterAcrossOrientations() {
        #expect(MorseFace.height(matchingMeter: 16) == 16)
        let peak = VoiceBars.peakHeight
        let height = MorseFace.height(matchingMeter: peak)
        #expect(height == 20)
        let upright = CompanionGeometry(height: MorseFace.height(matchingMeter: peak, vertical: true), vertical: true)
        #expect(abs(upright.size.width * upright.scale - height) < 0.001)
        #expect(upright.size.height > upright.size.width)
    }

    @Test func gaze() {
        #expect(CompanionExpression.listening.gaze.height > 0)
        #expect(CompanionExpression.thinking.gaze.height < 0)
        #expect(CompanionExpression.working.gaze.width > 0)
        #expect(CompanionExpression.landed.gaze == CompanionExpression.rest.gaze)
    }
}
