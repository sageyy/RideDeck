import Foundation

@main
struct HandlebarInputSmoke {
    static func main() {
        precondition(HandlebarInputPolicy.learnableKeys == [.up, .down, .set])
        precondition(HandlebarInputPolicy.doubleKey(for: .up) == .upDouble)
        precondition(HandlebarInputPolicy.doubleKey(for: .down) == .downDouble)
        precondition(HandlebarInputPolicy.doubleKey(for: .set) == nil)
        precondition(HandlebarInputPolicy.isDoublePress(previous: .up, current: .up, interval: 0.2))
        precondition(!HandlebarInputPolicy.isDoublePress(previous: .up, current: .up, interval: 0.04))
        precondition(!HandlebarInputPolicy.isDoublePress(previous: .up, current: .up, interval: 0.5))
        precondition(!HandlebarInputPolicy.isDoublePress(previous: .up, current: .down, interval: 0.2))

        var vehicle = Vehicle(name: "春风", category: .street, brand: .cfmoto)
        vehicle.setHandlebarSignature("volumeUp", for: .upDouble) // 旧版误录的签名不应抢走单击。
        precondition(HandlebarInputPolicy.key(for: "volumeUp", in: vehicle, fallback: .up) == .up)
        precondition(HandlebarInputPolicy.key(for: "previousTrack", in: vehicle, fallback: .upDouble) == .upDouble)
        precondition(!HandlebarInputPolicy.needsExclusiveMedia(in: vehicle))
        vehicle.setHandlebarSignature("volumeDown", for: .up)
        let remappedUp = HandlebarInputPolicy.key(for: "volumeDown", in: vehicle, fallback: .down)
        precondition(remappedUp == .up && remappedUp.flatMap(HandlebarInputPolicy.doubleKey) == .upDouble)
        precondition(HandlebarInputPolicy.key(for: "volumeUp", in: vehicle, fallback: .up) == nil)
        vehicle.setHandlebarSignature("pxc:900:12:AQ==", for: .down)
        precondition(HandlebarInputPolicy.key(for: "pxc:900:55:AQ==", in: vehicle) == .down)
        precondition(HandlebarInputPolicy.key(for: "pxc:900:55:Ag==", in: vehicle) == nil)
        vehicle.setHandlebarSignature("nextTrack", for: .set)
        precondition(HandlebarInputPolicy.key(for: "nextTrack", in: vehicle, fallback: .downDouble) == .set)
        precondition(HandlebarInputPolicy.needsExclusiveMedia(in: vehicle))
        let other = Vehicle(name: "另一辆春风", category: .street, brand: .cfmoto)
        precondition(HandlebarInputPolicy.key(for: "pxc:900:55:AQ==", in: other) == nil)
        print("春风手把键学习与映射测试通过")
    }
}
