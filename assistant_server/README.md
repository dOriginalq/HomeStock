# HomeStock assistant server

Hosts the AI model for the app's Assistant. The app works without it: common requests are handled by rules on the phone, and only messages the rules do not recognise are sent here.

| File | Purpose |
|---|---|
| `HomeStock_Assistant_Colab.ipynb` | Open this in Google Colab. Generated, so do not edit it by hand. |
| `server.py` | The server. Standard library only until a model is loaded. |
| `tools.json` | The eight actions the model may propose. |
| `build_notebook.py` | Rebuilds the notebook after `server.py` or `tools.json` changes. |
| `test_server.py` | Tests. No model needed. |
| `check_model.py` | Sends free-form requests to the real model and scores the answers. |
| `models/` | Local copy of the model. Ignored by Git. |

## Connect the app

1. Upload the notebook to Colab and run every cell.
2. In the app open **Assistant**, tap the cloud icon, and paste the address and token from the last cell.
3. Tap **Test connection**, then **Save**.

The model is FunctionGemma 270M, about 0.6 GB, from [Unsloth's copy](https://huggingface.co/unsloth/functiongemma-270m-it). It needs no account. Using it means accepting the [Gemma terms](https://ai.google.dev/gemma/terms).

A build can also preset the address:

```powershell
flutter run --dart-define=ASSISTANT_URL=https://example.trycloudflare.com --dart-define=ASSISTANT_TOKEN=token
```

## API

Every request needs `Authorization: Bearer <token>`.

- `GET /health` returns `{"status": "ok", "model_loaded": false, "model": null}`
- `POST /v1/plan` with `{"message": "..."}` returns `{"actions": [{"name": "create_rooms", "arguments": {"names": ["Attic"]}}]}`
- Errors: `401 unauthorized`, `400 bad_request`, `413 too_large`, `503 model_not_loaded`, `500 generation_failed`

## Limits

- The Colab address and token change every session.
- Colab's terms restrict using it to host services. Use it for development and demos, and run `server.py` on an ordinary host for real use.
- The app sends only the message text. That text can still contain names the user typed.

## Run locally

```powershell
python -m unittest test_server
```

```powershell
python server.py
```

Add `--model` to load the model. This needs PyTorch, `transformers` and `accelerate`:

```powershell
python server.py --model
```

GitHub Actions runs all of this in `.github/workflows/assistant-tests.yml`.
