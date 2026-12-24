"""Builds HomeStock_Assistant_Colab.ipynb from server.py and tools.json.

Run it after editing either file. `--check` only verifies the notebook.
"""

import json
import sys
from pathlib import Path

HERE = Path(__file__).parent
NOTEBOOK = HERE / "HomeStock_Assistant_Colab.ipynb"

INTRO = """# HomeStock assistant server

Hosts the AI model that the HomeStock app calls for free-form requests.

1. Run the cells from top to bottom.
2. Copy the address and token from the last cell.
3. In the app open **Assistant**, tap the cloud icon, paste both, tap **Test connection**, then **Save**.

The model is FunctionGemma 270M, about 0.6 GB. Colab downloads it over Google's network, not yours, and needs no Hugging Face account. By using it you accept the [Gemma terms](https://ai.google.dev/gemma/terms). To test the connection without a model, set `DOWNLOAD_MODEL = False`.

Use this for development and demos only. The address changes every session, sessions end on their own, and Colab's terms restrict using it to host services."""

CONFIG = """DOWNLOAD_MODEL = True  # About 0.6 GB.
PORT = 8000"""

START = """import secrets, threading
import assistant_server as srv

tools = srv.load_tools("tools.json")
model = None
if DOWNLOAD_MODEL:
    %pip install -q "transformers>=4.57" accelerate
    model = srv.FunctionGemma(tools)

if "server" in globals():  # Allows this cell to be run again.
    server.shutdown()
    server.server_close()
TOKEN = secrets.token_urlsafe(24)
server = srv.AssistantServer(PORT, TOKEN, tools, model)
threading.Thread(target=server.serve_forever, daemon=True).start()
print("Server running. Model loaded:", model is not None)"""

TUNNEL = """import os, re, subprocess, threading, urllib.request

if not os.path.exists("cloudflared"):
    urllib.request.urlretrieve(
        "https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-amd64",
        "cloudflared",
    )
    os.chmod("cloudflared", 0o755)
if "tunnel" in globals():
    tunnel.terminate()
tunnel = subprocess.Popen(
    ["./cloudflared", "tunnel", "--no-autoupdate", "--url", f"http://127.0.0.1:{PORT}"],
    stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
)
address = None
for line in tunnel.stdout:
    found = re.search(r"https://[a-z0-9-]+\\.trycloudflare\\.com", line)
    if found:
        address = found.group()
        break
if address is None:
    raise RuntimeError("The tunnel did not start. Run this cell again.")
# Keep reading, or the tunnel stalls once its output buffer is full.
threading.Thread(target=lambda: [None for _ in tunnel.stdout], daemon=True).start()
print("Server address:", address)
print("Access token:  ", TOKEN)
print("Anyone with both can use this server. Keep this output private.")"""


def cell(kind, source):
    lines = source.splitlines(keepends=True)
    if kind == "markdown":
        return {"cell_type": kind, "metadata": {}, "source": lines}
    return {
        "cell_type": kind,
        "execution_count": None,
        "metadata": {},
        "outputs": [],
        "source": lines,
    }


def build():
    server = (HERE / "server.py").read_text(encoding="utf-8")
    tools = (HERE / "tools.json").read_text(encoding="utf-8")
    cells = [
        cell("markdown", INTRO),
        cell("code", CONFIG),
        cell("code", "%%writefile tools.json\n" + tools),
        cell("code", "%%writefile assistant_server.py\n" + server),
        cell("code", START),
        cell("code", TUNNEL),
    ]
    notebook = {
        "cells": cells,
        "metadata": {
            "colab": {"provenance": []},
            "kernelspec": {"display_name": "Python 3", "name": "python3"},
            "language_info": {"name": "python"},
        },
        "nbformat": 4,
        "nbformat_minor": 0,
    }
    return json.dumps(notebook, indent=1) + "\n"


if __name__ == "__main__":
    text = build()
    if "--check" in sys.argv:
        if NOTEBOOK.read_text(encoding="utf-8") != text:
            sys.exit("The notebook is out of date. Run build_notebook.py.")
        print("Notebook is up to date.")
    else:
        NOTEBOOK.write_text(text, encoding="utf-8", newline="\n")
        print(f"Wrote {NOTEBOOK.name}")
