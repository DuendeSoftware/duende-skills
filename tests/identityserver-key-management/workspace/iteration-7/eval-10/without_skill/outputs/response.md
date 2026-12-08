# Signing with a non-exportable Azure Key Vault key

Because the private key never leaves the vault, you can't load it as an `X509Certificate2` with a private key. Instead, every signing operation has to call Key Vault's `sign` API. Automatic key management can't do this, because it generates and stores keys itself, so turn it off.

## Approach
1. Create an RSA (or RSA-HSM) key or certificate in Key Vault with a non-exportable key, and grant the app's managed identity `sign` and `get` (for example with the "Key Vault Crypto User" role).
2. Write a custom `SecurityKey` + `SignatureProvider` (a `CryptoProviderFactory`) that sends the hash to `CryptographyClient.SignAsync`.
3. Register a custom `ISigningCredentialStore` and `IValidationKeysStore` so IdentityServer signs through the vault and publishes the public key in JWKS.

```csharp
// packages: Azure.Identity, Azure.Security.KeyVault.Keys
public sealed class KeyVaultRsaSecurityKey : AsymmetricSecurityKey
{
    public KeyVaultRsaSecurityKey(CryptographyClient client, RSA publicKey, string kid)
    { Client = client; PublicKey = publicKey; KeyId = kid;
      CryptoProviderFactory = new KeyVaultCryptoProviderFactory(); }
    public CryptographyClient Client { get; }
    public RSA PublicKey { get; }
    public override int KeySize => PublicKey.KeySize;
    [Obsolete] public override bool HasPrivateKey => true;
    public override PrivateKeyStatus PrivateKeyStatus => PrivateKeyStatus.Exists;
}

public sealed class KeyVaultCryptoProviderFactory : CryptoProviderFactory
{
    public override SignatureProvider CreateForSigning(SecurityKey key, string alg)
        => key is KeyVaultRsaSecurityKey k ? new KeyVaultSignatureProvider(k, alg) : base.CreateForSigning(key, alg);
}

public sealed class KeyVaultSignatureProvider(KeyVaultRsaSecurityKey key, string alg) : SignatureProvider(key, alg)
{
    public override byte[] Sign(byte[] input)
    {
        var digest = SHA256.HashData(input);
        return key.Client.Sign(SignatureAlgorithm.RS256, digest).Signature;
    }
    public override bool Verify(byte[] input, byte[] signature)
        => key.PublicKey.VerifyData(input, signature, HashAlgorithmName.SHA256, RSASignaturePadding.Pkcs1);
    public override bool Verify(byte[] input, int io, int il, byte[] sig, int so, int sl)
        => Verify(input.AsSpan(io, il).ToArray(), sig.AsSpan(so, sl).ToArray());
    protected override void Dispose(bool disposing) { }
}

public sealed class KeyVaultSigningStore(KeyVaultRsaSecurityKey key) : ISigningCredentialStore, IValidationKeysStore
{
    public Task<SigningCredentials> GetSigningCredentialsAsync()
        => Task.FromResult(new SigningCredentials(key, SecurityAlgorithms.RsaSha256));
    public Task<IEnumerable<SecurityKeyInfo>> GetValidationKeysAsync()
        => Task.FromResult<IEnumerable<SecurityKeyInfo>>(new[] {
            new SecurityKeyInfo { Key = new RsaSecurityKey(key.PublicKey) { KeyId = key.KeyId },
                                  SigningAlgorithm = SecurityAlgorithms.RsaSha256 } });
}
```

Registration:
```csharp
var keyId = new Uri(builder.Configuration["KeyVault:SigningKeyId"]!); // https://vault.vault.azure.net/keys/idsrv-signing/<version>
var cred = new DefaultAzureCredential();
var kvKey = new KeyClient(new Uri(keyId.GetLeftPart(UriPartial.Authority)), cred)
    .GetKey(keyId.Segments[2].TrimEnd('/'), keyId.Segments.ElementAtOrDefault(3)).Value;
var crypto = new CryptographyClient(kvKey.Id, cred);
var signingKey = new KeyVaultRsaSecurityKey(crypto, kvKey.Key.ToRSA(), kvKey.Properties.Version);

builder.Services.AddSingleton(new KeyVaultSigningStore(signingKey));
builder.Services.AddIdentityServer(o => o.KeyManagement.Enabled = false)
    /* clients, scopes ... */;
builder.Services.AddSingleton<ISigningCredentialStore>(sp => sp.GetRequiredService<KeyVaultSigningStore>());
builder.Services.AddSingleton<IValidationKeysStore>(sp => sp.GetRequiredService<KeyVaultSigningStore>());
```

## SAML
SAML signs with XML-DSig (rsa-sha256) and publishes an **X.509 certificate** in metadata. To support it:
- Create the vault object as a **Key Vault certificate** with a non-exportable key, so you have a certificate to publish in metadata (`CertificateClient.GetCertificate(...).Value.Cer`).
- The XML signer also needs to sign through the vault. `SignedXml` uses an `AsymmetricAlgorithm`, so give it an `RSA` subclass whose `SignHash` calls `CryptographyClient.Sign` (and whose `ExportParameters(false)` returns the public parameters). Plug that into the SAML component's signing-credential or certificate extension point so it uses the same key as OIDC.
- Rotation: publish the new certificate in SAML metadata and JWKS (as a validation key) before switching, and tell the SP admins.

## Considerations
- Every token issued makes a network call to Key Vault. Watch latency and throttling (Key Vault has per-vault transaction limits), and consider Managed HSM for high volumes.
- Pin a specific key version and rotate on purpose. To rotate, create a new version, announce it, switch, then retire the old one.
