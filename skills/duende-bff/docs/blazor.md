# Blazor Integration

Extends `duende-bff` SKILL.md (Pattern 11).

### Blazor Server

```csharp
// ✅ Blazor Server: AddBlazorServer() integrates BFF session management with the circuit model
builder.Services.AddBff()
    .ConfigureOpenIdConnect(options =>
    {
        options.Authority = "https://identity.example.com";
        options.ClientId = "blazor-server";
        options.ClientSecret = "secret";
        options.ResponseType = "code";
        options.Scope.Add("api1");
        options.Scope.Add("offline_access");
        options.SaveTokens = true;
    })
    .AddBlazorServer();
```

`AddBlazorServer()` integrates BFF session management with Blazor Server's circuit model. Long-lived circuits may encounter expired sessions — configure appropriate polling intervals via `BffBlazorServerOptions`.

### Blazor WASM (Client)

```csharp
// ✅ Server-side Program.cs
builder.Services.AddBff()
    .ConfigureOpenIdConnect(options =>
    {
        options.Authority = "https://identity.example.com";
        options.ClientId = "blazor-wasm";
        options.ClientSecret = "secret";
        options.ResponseType = "code";
        options.Scope.Add("api1");
        options.Scope.Add("offline_access");
        options.SaveTokens = true;
    })
    .AddBffBlazorClient();
```

```csharp
// ✅ Client-side Program.cs (WASM project)
builder.Services.AddBffBlazorClient(options =>
{
    options.RemoteApiPath = "/api/remote";
    options.WebAssemblyStateProviderPollingInterval = 30000; // milliseconds (default 5000)
});

// AddLocalApiHttpClient<T>() creates a typed HTTP client that routes through the BFF host
builder.Services.AddLocalApiHttpClient<WeatherClient>();
```

### BffBlazorServerOptions

Configured via `AddBlazorServer(opt => ...)` (options.mdx:324-339).

| Option                               | Default | Purpose                                   |
| ------------------------------------ | ------- | ----------------------------------------- |
| `ServerStateProviderPollingInterval` | 5000 ms | Delay (ms) between `/bff/user` polls      |

### BffBlazorClientOptions

Configured via `AddBffBlazorClient(opt => ...)` (options.mdx:343-378).

| Option                                   | Default     | Purpose                                         |
| ---------------------------------------- | ----------- | ----------------------------------------------- |
| `RemoteApiPath`                          | —           | Base path for remote APIs                       |
| `RemoteApiBaseAddress`                   | (from host) | Base address for remote APIs                    |
| `StateProviderBaseAddress`               | (from host) | Base address for `/bff/user` calls              |
| `WebAssemblyStateProviderPollingDelay`   | 1000 ms     | Delay (ms) before polling starts                |
| `WebAssemblyStateProviderPollingInterval`| 5000 ms     | Delay (ms) between `/bff/user` polls            |

---
