"""HomeStock assistant server: turns one chat message into proposed actions.

Runs on Google Colab (see HomeStock_Assistant_Colab.ipynb) or on any machine
with Python 3.9+. It needs no third-party package until a model is loaded.

    GET  /health   -> {"status": "ok", "model_loaded": bool, "model": str|null}
    POST /v1/plan  {"message": "..."}
                   -> {"actions": [{"name": "...", "arguments": {...}}]}

Every request needs "Authorization: Bearer <token>". The server only proposes
actions: the app checks them, shows a preview and asks before changing data.
Message text is never logged.
"""

from __future__ import annotations

import argparse
import hmac
import json
import os
import re
import secrets
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

# Unsloth's copy of google/functiongemma-270m-it. It is under the same Gemma
# terms (https://ai.google.dev/gemma/terms) but needs no sign-in. The revision
# is pinned so that a later change to the copy cannot alter our results.
MODEL_ID = "unsloth/functiongemma-270m-it"
MODEL_REVISION = "79eaaa84125b897f5a0ad6638362b864fec813ad"
# Used instead of a download when it exists. Ignored by Git.
LOCAL_MODEL_DIR = Path(__file__).with_name("models") / "functiongemma-270m-it"
MAX_BODY_BYTES = 8192
MAX_MESSAGE_CHARS = 500
MAX_ACTIONS = 10

# The model card requires this exact developer message to turn on tool calls.
DEVELOPER_PROMPT = (
    "You are a model that can do function calling with the following functions"
)


def load_tools(path=None):
    path = Path(path) if path else Path(__file__).with_name("tools.json")
    return json.loads(path.read_text(encoding="utf-8"))


# --- Reading FunctionGemma output -------------------------------------------
# Format: <start_function_call>call:name{key:<escape>text<escape>,n:4}
#         <end_function_call>
# https://ai.google.dev/gemma/docs/functiongemma/formatting-and-best-practices

_CALL = re.compile(r"<start_function_call>\s*call:(\w+)")
_ESCAPE = "<escape>"
_END = "<end_function_call>"


class _Reader:
    def __init__(self, text, pos):
        self.text, self.pos = text, pos

    def space(self):
        while self.pos < len(self.text) and self.text[self.pos].isspace():
            self.pos += 1

    def take(self, token):
        self.space()
        if not self.text.startswith(token, self.pos):
            return False
        self.pos += len(token)
        return True

    def expect(self, token):
        if not self.take(token):
            raise ValueError(f"expected {token!r} at {self.pos}")

    def value(self):
        if self.take(_ESCAPE):
            end = self.text.index(_ESCAPE, self.pos)
            text, self.pos = self.text[self.pos:end], end + len(_ESCAPE)
            return text
        if self.take("["):
            items = []
            while not self.take("]"):
                items.append(self.value())
                if not self.take(","):
                    self.expect("]")
                    break
            return items
        if self.take("{"):
            return self.fields()
        match = re.compile(r"[^,}\]<]+").match(self.text, self.pos)
        if not match:
            raise ValueError(f"no value at {self.pos}")
        self.pos = match.end()
        return _bare(match.group().strip())

    def fields(self):
        result = {}
        while not self.take("}"):
            self.space()
            match = re.compile(r"(\w+)\s*:").match(self.text, self.pos)
            if not match:
                raise ValueError(f"no key at {self.pos}")
            self.pos = match.end()
            result[match.group(1)] = self.value()
            if not self.take(","):
                self.expect("}")
                break
        return result


def _bare(text):
    if text.lower() in ("true", "false"):
        return text.lower() == "true"
    if text.lower() in ("null", "none"):
        return None
    for cast in (int, float):
        try:
            return cast(text)
        except ValueError:
            pass
    return text


def parse_calls(output, tools):
    """Returns the actions in a model reply.

    Raises ValueError if any call is malformed, cut off or not a known action,
    so the app never receives half of what the user asked for.
    """
    known = {t["function"]["name"]: t["function"]["parameters"] for t in tools}
    actions = []
    for match in _CALL.finditer(output):
        name = match.group(1)
        if name not in known:
            raise ValueError(f"unknown action {name}")
        reader = _Reader(output, match.end())
        reader.expect("{")
        arguments = reader.fields()
        reader.expect(_END)
        arguments = {k: v for k, v in arguments.items() if v is not None}
        if not set(arguments) <= set(known[name]["properties"]):
            raise ValueError(f"unknown argument for {name}")
        actions.append({"name": name, "arguments": arguments})
    if len(actions) > MAX_ACTIONS:
        raise ValueError("too many actions")
    return actions


# --- Model ------------------------------------------------------------------


class FunctionGemma:
    """Loads the model, downloading it first if there is no local copy."""

    def __init__(self, tools, model_id=MODEL_ID, revision=MODEL_REVISION):
        from transformers import AutoModelForCausalLM, AutoProcessor

        self.model_id = model_id
        self._tools = tools
        source, options = model_id, {"revision": revision}
        if model_id == MODEL_ID and (LOCAL_MODEL_DIR / "model.safetensors").exists():
            source, options = str(LOCAL_MODEL_DIR), {}
        self._processor = AutoProcessor.from_pretrained(source, **options)
        self._model = AutoModelForCausalLM.from_pretrained(
            source, dtype="auto", device_map="auto", **options
        )
        self._lock = threading.Lock()

    def generate(self, message):
        inputs = self._processor.apply_chat_template(
            [
                {"role": "developer", "content": DEVELOPER_PROMPT},
                {"role": "user", "content": message},
            ],
            tools=self._tools,
            add_generation_prompt=True,
            return_dict=True,
            return_tensors="pt",
        )
        with self._lock:
            out = self._model.generate(
                **inputs.to(self._model.device),
                pad_token_id=self._processor.eos_token_id,
                max_new_tokens=256,
                do_sample=False,
            )
        new_tokens = out[0][len(inputs["input_ids"][0]):]
        return self._processor.decode(new_tokens, skip_special_tokens=True)


# --- HTTP -------------------------------------------------------------------


class AssistantServer(ThreadingHTTPServer):
    daemon_threads = True

    def __init__(self, port, token, tools, model=None, host="127.0.0.1"):
        if not token:
            raise ValueError("an access token is required")
        super().__init__((host, port), _Handler)
        self.token = token
        self.tools = tools
        self.model = model


class _Handler(BaseHTTPRequestHandler):
    server_version = "HomeStockAssistant"
    sys_version = ""
    timeout = 30

    def _reply(self, status, body):
        data = json.dumps(body).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(data)))
        # Lets the browser demo call the server. The token still protects it.
        self.send_header("Access-Control-Allow-Origin", "*")
        self.end_headers()
        self.wfile.write(data)

    def _authorised(self):
        sent = self.headers.get("Authorization", "").encode("utf-8", "replace")
        expected = f"Bearer {self.server.token}".encode("utf-8")
        if hmac.compare_digest(sent, expected):
            return True
        self.close_connection = True
        self._reply(401, {"error": "unauthorized"})
        return False

    def do_OPTIONS(self):
        self.send_response(204)
        self.send_header("Access-Control-Allow-Origin", "*")
        self.send_header("Access-Control-Allow-Methods", "GET, POST, OPTIONS")
        self.send_header(
            "Access-Control-Allow-Headers", "Authorization, Content-Type"
        )
        self.send_header("Content-Length", "0")
        self.end_headers()

    def do_GET(self):
        if not self._authorised():
            return
        if self.path != "/health":
            return self._reply(404, {"error": "not_found"})
        model = self.server.model
        self._reply(
            200,
            {
                "status": "ok",
                "model_loaded": model is not None,
                "model": model.model_id if model else None,
            },
        )

    def do_POST(self):
        if not self._authorised():
            return
        if self.path != "/v1/plan":
            self.close_connection = True
            return self._reply(404, {"error": "not_found"})
        try:
            length = int(self.headers.get("Content-Length", ""))
        except ValueError:
            length = -1
        if length < 0 or length > MAX_BODY_BYTES:
            self.close_connection = True
            return self._reply(413, {"error": "too_large"})
        try:
            message = json.loads(self.rfile.read(length))["message"]
        except (ValueError, KeyError, TypeError):
            message = None
        if not isinstance(message, str) or not message.strip():
            return self._reply(400, {"error": "bad_request"})
        if len(message) > MAX_MESSAGE_CHARS:
            return self._reply(413, {"error": "too_large"})
        if self.server.model is None:
            return self._reply(503, {"error": "model_not_loaded"})
        try:
            output = self.server.model.generate(message.strip())
        except Exception as error:  # Keep serving after a failed generation.
            print(f"generation failed: {type(error).__name__}")
            return self._reply(500, {"error": "generation_failed"})
        try:
            actions = parse_calls(output, self.server.tools)
        except ValueError:
            actions = []
        self._reply(200, {"actions": actions})

    def log_message(self, format, *args):
        print(f"{self.command} {self.path} {args[1] if len(args) > 1 else ''}")


def main():
    parser = argparse.ArgumentParser(description="HomeStock assistant server")
    parser.add_argument("--port", type=int, default=8000)
    parser.add_argument(
        "--model",
        action="store_true",
        help=f"load {MODEL_ID}, downloading it if needed; without this the "
        "server runs with no model",
    )
    args = parser.parse_args()
    token = os.environ.get("ASSISTANT_TOKEN") or secrets.token_urlsafe(24)
    tools = load_tools()
    model = None
    if args.model:
        model = FunctionGemma(tools)
    server = AssistantServer(args.port, token, tools, model)
    print(f"Address: http://127.0.0.1:{args.port}\nAccess token: {token}")
    print(f"Model loaded: {model is not None}")
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
