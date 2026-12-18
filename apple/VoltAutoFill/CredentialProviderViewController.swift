import AuthenticationServices

/// AutoFill extension, to be implemented in sprint 7 (X-1). Cancels every request until then.
final class CredentialProviderViewController: ASCredentialProviderViewController {
    override func prepareCredentialList(for serviceIdentifiers: [ASCredentialServiceIdentifier]) {
        extensionContext.cancelRequest(
            withError: ASExtensionError(.userCanceled)
        )
    }
}
