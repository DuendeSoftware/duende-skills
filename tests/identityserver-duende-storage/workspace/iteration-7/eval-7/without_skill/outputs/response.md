# SAML provider validation fails after AddDynamicSchemas()

The likely cause: with **dynamic (runtime-editable) schemas**, the schemas come from the database instead of being registered in code. `AddSamlDynamicProvider()` registers the SAML provider type and its handler. It probably contributes its extended-property schema only to the static or code-defined schema set. When you switch to dynamic schemas, that schema isn't in the stored schemas, so the extended properties are treated as unknown or invalid.

Fixes:
1. Make sure the SAML provider schema exists in the dynamic schema store. Seed or import it once, through the admin API or a migration, or add it on startup if it's missing.
2. Check the order of registration. Call `AddSamlDynamicProvider()` before or with `AddDynamicSchemas()`, as the docs say, so its schema can be added.
3. Check that property names and types match the schema exactly (case, and type such as string vs bool).
4. Look at the validation error details to see which property fails.

In short, dynamic schemas mean you own the schema data. Code registrations don't change it automatically.
