import Foundation

@main struct InstrumentProtocolSmoke {
    static func main() throws {
        func capture(_ width: UInt16, _ height: UInt16, fps: UInt32 = 0, encoder: UInt32 = 0) -> Data {
            var data = Data()
            data.appendLE(width); data.appendLE(height); data.appendLE(fps); data.appendLE(encoder)
            return data
        }

        let legacy = try PxcConnection.validatedMediaSize(capture(800, 386))
        precondition(legacy.width == 800 && legacy.height == 384 && legacy.fps == 30)
        let rt = try PxcConnection.captureConfiguration(capture(480, 720), variant: .ns125la)
        precondition(rt.size.width == 480 && rt.size.height == 720 && rt.size.fps == 24)
        precondition(rt.encoder == 3 && rt.replyPayload.count == 8)
        let la = try PxcConnection.captureConfiguration(capture(448, 384), variant: .ns150la)
        precondition(la.size.width == 448 && la.size.height == 384 && la.replyPayload.count == 8)
        let travel = try PxcConnection.captureConfiguration(capture(450, 834, fps: 25), variant: .yilianTravel)
        precondition(travel.size.width == 448 && travel.size.height == 832 && travel.encoder == 0)
        precondition((try? PxcConnection.captureConfiguration(Data([0, 1, 2]), variant: .ns125la)) == nil)
        precondition((try? PxcConnection.captureConfiguration(capture(480, 4096), variant: .ns125la)) == nil)

        let queue = InstrumentFrameAdmission(maximumFrames: 2, maximumBytes: 10)
        precondition(queue.reserve(bytes: 5, keyframe: true) == .accept)
        precondition(queue.reserve(bytes: 6, keyframe: false) == .requestIDR)
        queue.release(bytes: 5)
        precondition(queue.reserve(bytes: 2, keyframe: false) == .discard)
        precondition(queue.reserve(bytes: 2, keyframe: true) == .accept)
        precondition(queue.reserve(bytes: 2, keyframe: false) == .accept)
        precondition(queue.reserve(bytes: 2, keyframe: false) == .requestIDR)
        queue.release(bytes: 2); queue.release(bytes: 2)
        precondition(queue.reserve(bytes: 10, keyframe: true) == .accept)
        queue.release(bytes: 10)
        print("仪表媒体握手与视频队列测试通过")
    }
}
