import SwiftUI

struct AboutView: View {
    private let version =
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""

    var body: some View {
        Form {
            LabeledContent("Version", value: version)
            Section("Licenses") {
                Text(verbatim: "EFF Large Wordlist, Electronic Frontier Foundation, CC BY 3.0 US")
                Text(verbatim: "libsodium, Frank Denis, ISC License")
                Text(verbatim: "swift-sodium, Frank Denis, ISC License")
            }
        }
        .navigationTitle("About")
    }
}
