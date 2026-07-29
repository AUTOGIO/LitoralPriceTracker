# Raw NFC-e data

Place Supermercado Litoral receipt dumps here as:

```
data/raw/NOTAS_LITORAL/
  2020/*.xml … 2026/*.xml
  NFCE_*.txt          # optional SEFAZ pipe dumps
```

This tree is **gitignored** (large) and must stay that way.

## Privacy

NFC-e XML often includes consumer identity fields (`<dest>`, `<CPF>`). Treat
`data/raw/NOTAS_LITORAL/` as personal fiscal data:

- Never `git add -f` this folder or upload raw dumps to shared clouds.
- Prefer the aggregated `litoral.sqlite` artifact (product/price analytics only).
- Keep backups of raw dumps offline / encrypted if needed.

Rebuild the app snapshot with:

```bash
./scripts/rebuild-db.sh
```
