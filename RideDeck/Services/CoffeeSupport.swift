import Foundation

/// Only hands off a recipient. Payment stays inside the selected payment app.
enum CoffeeSupport {
    private static let recipientID = "2088102771768412"
    // An explicit fallback when Alipay opens without showing the transfer page.
    static let alipayAccount = "xjyy20@126.com"

    static let weChatCodeFilename = "WeChatCoffeeQR.png"
    static let weChatCodeURL = Bundle.main.url(forResource: weChatCodeFilename, withExtension: nil)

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
