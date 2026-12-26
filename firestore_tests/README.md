# Firestore emulator tests

Checks the drafted rules in `docs/database/firestore_rules.md` and the item-move transaction. Needs Node 20+ and Java 21+. Run by `.github/workflows/assistant-tests.yml`.

The transaction is a JavaScript port of `moveItem`, so change `run.mjs` whenever the Dart version changes.
