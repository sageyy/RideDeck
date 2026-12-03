import Foundation
import NetworkExtension

/// Joins the configured dashboard Wi-Fi before casting. Requires the Hotspot Configuration
/// entitlement; when the signing identity lacks it, the callback returns an error and the
/// caller falls back to the system's own Wi-Fi auto-join.
enum WiFiAutoJoin {
    enum Outcome { case accepted, alreadyAssociated }
    static func join(ssid: String, password: String, isOpen: Bool, completion: @escaping (Result<Outcome, Error>) -> Void) {
        guard !ssid.isEmpty else {
            completion(.failure(JoinError.missingSSID)); return
        }
        // An empty passphrase must never be turned into an open-network configuration:
        // iOS would reject it as a wrong password and could persist a broken hotspot config.
        guard isOpen || !password.isEmpty else {
            completion(.failure(JoinError.missingPassword)); return
        }
        let configuration: NEHotspotConfiguration
        if isOpen {
            configuration = NEHotspotConfiguration(ssid: ssid)
        } else {
            configuration = NEHotspotConfiguration(ssid: ssid, passphrase: password, isWEP: false)
        }
        // Persist a correct configuration like a user-added network so iOS can auto-join it too.
        configuration.joinOnce = false
        NEHotspotConfigurationManager.shared.apply(configuration) { error in
            DispatchQueue.main.async {
                if let error {
                    let details = error as NSError
                    if details.domain == NEHotspotConfigurationErrorDomain,
                       details.code == NEHotspotConfigurationError.alreadyAssociated.rawValue {
                        completion(.success(.alreadyAssociated))
                    } else { completion(.failure(error)) }
                } else {
                    completion(.success(.accepted))
                }
            }
        }
    }

    static func describe(_ error: Error) -> String {
        let details = error as NSError
        return "\(error.localizedDescription) [code=\(details.code), domain=\(details.domain)]"
    }

    enum JoinError: LocalizedError {
        case missingSSID
        case missingPassword
        var errorDescription: String? {
            switch self {
            case .missingSSID: return CWL("Wi-Fi 名称为空")
            case .missingPassword: return CWL("Wi-Fi 密码未读取到，为避免写入错误密码已跳过 App 自动加入")
            }
        }
    }
}
