# `User.FindFirst("sub")` returns null

The JWT bearer handler, by default, uses the inbound claim type map (`JwtSecurityTokenHandler.DefaultInboundClaimTypeMap` / `JsonWebTokenHandler` equivalent) to rename short JWT claim names to long WS-* URIs. `sub` becomes `http://schemas.xmlsoap.org/ws/2005/05/identity/claims/nameidentifier`, `role` becomes `http://schemas.microsoft.com/ws/2008/06/identity/claims/role`, etc. The claim is there — under a different type.

## Fix: turn off mapping
```csharp
builder.Services.AddAuthentication("Bearer")
    .AddJwtBearer("Bearer", options =>
    {
        options.Authority = "https://localhost:5001";
        options.Audience = "api1";
        options.MapInboundClaims = false;   // keep "sub", "role", "name" as-is
        options.TokenValidationParameters.NameClaimType = "name";
        options.TokenValidationParameters.RoleClaimType = "role";
        options.TokenValidationParameters.ValidTypes = ["at+jwt"];
    });
```
Or globally (before auth is configured):
```csharp
JsonWebTokenHandler.DefaultInboundClaimTypeMap.Clear();
JwtSecurityTokenHandler.DefaultInboundClaimTypeMap.Clear();
```
Setting `NameClaimType`/`RoleClaimType` is important so `User.Identity.Name` and `[Authorize(Roles=...)]`/`IsInRole` keep working with the short names.

Alternative (not recommended): `User.FindFirst(ClaimTypes.NameIdentifier)`. Same issue applies in the OIDC client handler — set `MapInboundClaims = false` there too.
