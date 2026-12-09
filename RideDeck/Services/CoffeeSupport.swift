import Foundation

/// Only hands off a recipient. Payment stays inside the selected payment app.
enum CoffeeSupport {
    // The full URL from the owner's Alipay collection QR. Do not add an amount or account parameters.
    static let alipayURL = URL(string: "https://qr.alipay.com/fkx14851whyqepewwpazva9")!

    static let weChatCodeFilename = "WeChatCoffeeQR.png"
    static let weChatCodeURL = Bundle.main.url(forResource: weChatCodeFilename, withExtension: nil)
}
