import CryptoKit
import Foundation

@main
struct CoffeeSupportSmoke {
    static func main() throws {
        let url = URLComponents(url: CoffeeSupport.alipayURL, resolvingAgainstBaseURL: false)!
        precondition(url.scheme == "alipays" && url.host == "platformapi" && url.path == "/startapp")
        let params = Dictionary(uniqueKeysWithValues: (url.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        precondition(params == ["appId": "20000116", "actionType": "toAccount", "sourceId": "globalSearch", "userId": "2088102771768412"])
        precondition(CoffeeSupport.alipayAccount == "xjyy20@126.com")

        let codeURL = URL(fileURLWithPath: "RideDeck/Resources/Support/\(CoffeeSupport.weChatCodeFilename)")
        let png = try Data(contentsOf: codeURL)
        let checksum = SHA256.hash(data: png).map { String(format: "%02x", $0) }.joined()
        // Pin the supplied payment destination; change only when the owner replaces the code.
        precondition(checksum == "6a0366d9896e698998d4608ce122970f9c2bf5f60e9c6dff63c7b0e1e278912c")
        let info = try Data(contentsOf: URL(fileURLWithPath: "RideDeck/Info.plist"))
        let plist = try PropertyListSerialization.propertyList(from: info, options: [], format: nil) as! [String: Any]
        precondition((plist["NSPhotoLibraryAddUsageDescription"] as? String)?.isEmpty == false)
        print("Coffee support: amount-free Alipay handoff, original WeChat code and add-only Photos usage OK")
    }
}
