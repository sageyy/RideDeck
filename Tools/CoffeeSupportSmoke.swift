import Foundation

@main
struct CoffeeSupportSmoke {
    static func main() {
        let url = URLComponents(url: CoffeeSupport.alipayURL, resolvingAgainstBaseURL: false)!
        precondition(url.scheme == "alipays" && url.host == "platformapi" && url.path == "/startapp")
        let params = Dictionary(uniqueKeysWithValues: (url.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        precondition(params == ["appId": "20000116", "actionType": "toAccount", "sourceId": "globalSearch", "userId": "2088102771768412"])
        print("Alipay handoff contains only the intended recipient and no amount")
    }
}
