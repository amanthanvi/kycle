import Foundation

enum Endpoints {
    static let domain = Bundle.main.object(forInfoDictionaryKey: "Domain") as! String
    static let apiDomain = Bundle.main.object(forInfoDictionaryKey: "ApiDomain") as! String
    static let website = "https://\(domain)"
    static let appcastUrl = "\(website)/appcast.xml"
    static let supportUrl = "\(website)/support"
    static let repository = "https://github.com/amanthanvi/kycle"
    static let newIssueUrl = "\(repository)/issues/new"
    static let upstreamRepository = "https://github.com/lwouis/alt-tab-macos"
}
