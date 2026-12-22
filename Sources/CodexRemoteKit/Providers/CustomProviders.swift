/// The Swift half of every provider whose `provider.json` says `"type": "custom"`.
///
/// Use this for a service OpenTofu has no provider for. The folder in `providers/` still holds
/// its name, logo and the credentials to ask for; what is here is only the code that talks to it.
enum CustomProviders {
    static let all: [ProviderKind: CustomProvider] = [
        "boat": BoatProvider.custom,
        "existing-host": StaticHostProvider.custom,
    ]
}

/// How to build a custom provider from a connected account.
public struct CustomProvider: Sendable {
    /// Set when the account is a browser sign-in instead of the fields in `provider.json`.
    let signIn: ProviderSignIn?
    let make: @Sendable (ProviderAccount, [String: Secret]) throws -> ComputeProvider

    /// For a provider that asks for the `credentials` in its `provider.json`. Secret ones arrive
    /// in the second argument, the rest in `account.plainFields`.
    init(make: @escaping @Sendable (ProviderAccount, [String: Secret]) throws -> ComputeProvider) {
        signIn = nil
        self.make = make
    }

    init(signIn: ProviderSignIn) {
        self.signIn = signIn
        make = { account, _ in
            throw ProviderError.missingCredential(field: "a sign-in", provider: account.label)
        }
    }
}
