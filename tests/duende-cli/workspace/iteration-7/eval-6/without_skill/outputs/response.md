# "Can't determine a plugin version"

Normally the CLI infers the storage plugin version from the Duende packages referenced by your project. On an agent with no project, there is nothing to inspect, so specify the version explicitly:

```bash
duende storage migrate --provider sqlserver --plugin-version 1.2.3 --connection-string "$CONN"
```

Use the same version as the Duende package your app deploys with (pin it in your pipeline variables). Alternatively run the command from a checkout containing the project. Check `--help` for the exact option name.
