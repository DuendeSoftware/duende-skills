# DPoP with client credentials

Generate the key once (e.g. a script) and store it in configuration / a secret store at `DPoP:JsonWebKey`:

```csharp
var rsa = RSA.Create(2048);
var jwk = JsonWebKeyConverter.ConvertFromRSASecurityKey(new RsaSecurityKey(rsa));
jwk.Alg = "PS256";
Console.WriteLine(JsonSerializer.Serialize(jwk));
```

Program.cs:

```csharp
using Duende.AccessTokenManagement;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddDistributedMemoryCache();

var jwkJson = builder.Configuration["DPoP:JsonWebKey"]
    ?? throw new InvalidOperationException("DPoP:JsonWebKey missing");

builder.Services.AddClientCredentialsTokenManagement()
    .AddClient(ClientCredentialsClientName.Parse("masterdata.client"), client =>
    {
        client.TokenEndpoint = new Uri("https://sts.example.com/connect/token");
        client.ClientId = ClientId.Parse(builder.Configuration["IdentityServer:ClientId"]!);
        client.ClientSecret = ClientSecret.Parse(builder.Configuration["IdentityServer:ClientSecret"]!);
        client.Scope = Scope.Parse("invoice");
        client.DPoPJsonWebKey = DPoPProofKey.Parse(jwkJson);
    });

builder.Services.AddHttpClient("invoices", c =>
        c.BaseAddress = new Uri(builder.Configuration["Apis:InvoiceApi"]!))
    .AddClientCredentialsTokenHandler(ClientCredentialsClientName.Parse("masterdata.client"));

var app = builder.Build();
app.UseAuthentication();
app.UseAuthorization();

app.MapGet("/", () => "Hello World");
app.MapGet("/call-api", async (IHttpClientFactory f, CancellationToken ct) =>
{
    var client = f.CreateClient("invoices");
    return Results.Ok(await client.GetStringAsync("", ct));
});
app.Run();
```

Why load from config: if you generate a new key at startup, every restart (and every instance) has a different key, so cached DPoP-bound tokens no longer match and multiple instances can't share tokens. Keep the private key secret (Key Vault etc.), not in a committed appsettings.json. The handler automatically creates DPoP proofs per request and handles `DPoP-Nonce` challenges. The STS client must be configured to require/accept DPoP.
