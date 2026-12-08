# `duende storage verify` exit codes

Typical convention:
- **0** – schema is up to date; safe to deploy.
- **1** – schema is not at the expected version (pending migrations / mismatch); run `duende storage migrate` or fail the deployment.
- **other non-zero (e.g. 2)** – error: cannot connect, bad arguments, plugin problems. Treat as a hard failure.

Pipeline:

```bash
duende storage verify --provider sqlserver
case $? in
  0) echo "Schema OK";;
  1) echo "Schema out of date"; exit 1;;
  *) echo "Verify error"; exit 1;;
esac
```

Check `duende storage verify --help` for the exact codes of your version.
