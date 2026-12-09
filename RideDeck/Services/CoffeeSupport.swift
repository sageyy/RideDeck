import Foundation

/// Only hands off a recipient. Amount entry and confirmation always stay in Alipay.
enum CoffeeSupport {
    private static let recipientID = "2088102771768412"
    static let alipayURL: URL = {
        var url = URLComponents()
        url.scheme = "alipays"
        url.host = "platformapi"
        url.path = "/startapp"
        url.queryItems = [
            URLQueryItem(name: "appId", value: "20000116"),
            URLQueryItem(name: "actionType", value: "toAccount"),
            URLQueryItem(name: "sourceId", value: "globalSearch"),
            URLQueryItem(name: "userId", value: recipientID),
        ]
        return url.url!
    }()
}
