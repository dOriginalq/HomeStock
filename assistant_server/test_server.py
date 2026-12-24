"""Tests for server.py. Needs no model: python -m unittest test_server"""

import json
import threading
import unittest
import urllib.error
import urllib.request

import build_notebook
import server as srv

TOOLS = srv.load_tools()
TOKEN = "test-token"


def call(body):
    return f"<start_function_call>call:{body}<end_function_call>"


class StubModel:
    model_id = "stub"

    def __init__(self):
        self.output = ""

    def generate(self, message):
        if self.output == "raise":
            raise RuntimeError("boom")
        return self.output


class ParserTest(unittest.TestCase):
    def test_text_number_list_and_bool(self):
        out = call(
            "create_storage_units{count:4,room:<escape>Study<escape>,"
            "type:<escape>Shelf<escape>}"
        ) + call("export_labels{only_new:true}")
        self.assertEqual(
            srv.parse_calls(out, TOOLS),
            [
                {
                    "name": "create_storage_units",
                    "arguments": {"count": 4, "room": "Study", "type": "Shelf"},
                },
                {"name": "export_labels", "arguments": {"only_new": True}},
            ],
        )

    def test_punctuation_inside_text(self):
        out = call(
            "add_items{items:[<escape>nuts, bolts}<escape>,<escape>3 pens<escape>]"
            ",unit:<escape>Shelf 1<escape>}"
        )
        self.assertEqual(
            srv.parse_calls(out, TOOLS)[0]["arguments"]["items"],
            ["nuts, bolts}", "3 pens"],
        )

    def test_plain_text_has_no_actions(self):
        self.assertEqual(srv.parse_calls("Hello there!", TOOLS), [])

    def test_bad_calls_are_rejected(self):
        good = call("create_rooms{names:[<escape>Attic<escape>]}")
        for bad in (
            call("delete_everything{}"),
            call("create_rooms{names:[<escape>A<escape>],sql:<escape>x<escape>}"),
            "<start_function_call>call:create_rooms{names:[<escape>Att",
            "<start_function_call>call:create_rooms{names:[<escape>A<escape>]}",
            "<start_function_call>call:create_rooms",
        ):
            with self.subTest(bad), self.assertRaises(ValueError):
                srv.parse_calls(good + bad, TOOLS)


class HttpTest(unittest.TestCase):
    def setUp(self):
        self.model = StubModel()
        self.server = srv.AssistantServer(0, TOKEN, TOOLS, self.model)
        self.base = f"http://127.0.0.1:{self.server.server_address[1]}"
        threading.Thread(target=self.server.serve_forever, daemon=True).start()

    def tearDown(self):
        self.server.shutdown()
        self.server.server_close()

    def request(self, path, body=None, token=TOKEN, raw=None):
        data = raw if raw is not None else (
            None if body is None else json.dumps(body).encode()
        )
        request = urllib.request.Request(self.base + path, data=data)
        if token:
            request.add_header("Authorization", f"Bearer {token}")
        try:
            with urllib.request.urlopen(request, timeout=10) as reply:
                return reply.status, json.load(reply)
        except urllib.error.HTTPError as error:
            with error:
                return error.code, json.load(error)

    def test_health(self):
        self.assertEqual(
            self.request("/health"),
            (200, {"status": "ok", "model_loaded": True, "model": "stub"}),
        )

    def test_without_model(self):
        self.server.model = None
        self.assertFalse(self.request("/health")[1]["model_loaded"])
        self.assertEqual(
            self.request("/v1/plan", {"message": "hi"}),
            (503, {"error": "model_not_loaded"}),
        )

    def test_token_is_required(self):
        for token in (None, "wrong"):
            self.assertEqual(self.request("/health", token=token)[0], 401)
            self.assertEqual(
                self.request("/v1/plan", {"message": "x"}, token=token)[0], 401
            )

    def test_plan(self):
        self.model.output = call("list_storage_units{room:<escape>Study<escape>}")
        self.assertEqual(
            self.request("/v1/plan", {"message": "what is in there"}),
            (
                200,
                {
                    "actions": [
                        {
                            "name": "list_storage_units",
                            "arguments": {"room": "Study"},
                        }
                    ]
                },
            ),
        )

    def test_malformed_model_output_gives_no_actions(self):
        self.model.output = call("delete_everything{}")
        self.assertEqual(
            self.request("/v1/plan", {"message": "x"}), (200, {"actions": []})
        )

    def test_bad_requests(self):
        self.assertEqual(self.request("/v1/plan", {"message": " "})[0], 400)
        self.assertEqual(self.request("/v1/plan", {"message": 4})[0], 400)
        self.assertEqual(self.request("/v1/plan", [1])[0], 400)
        self.assertEqual(self.request("/v1/plan", raw=b"\xff{")[0], 400)
        self.assertEqual(self.request("/v1/plan", {"message": "x" * 501})[0], 413)
        self.assertEqual(self.request("/nope")[0], 404)

    def test_failed_generation_keeps_server_alive(self):
        self.model.output = "raise"
        self.assertEqual(self.request("/v1/plan", {"message": "x"})[0], 500)
        self.assertEqual(self.request("/health")[0], 200)


class NotebookTest(unittest.TestCase):
    def test_notebook_matches_sources(self):
        saved = build_notebook.NOTEBOOK.read_text(encoding="utf-8")
        self.assertEqual(saved, build_notebook.build())

    def test_model_is_on_and_needs_no_token(self):
        self.assertIn("DOWNLOAD_MODEL = True", build_notebook.CONFIG)
        self.assertNotIn("HF_TOKEN", build_notebook.build())


if __name__ == "__main__":
    unittest.main()
